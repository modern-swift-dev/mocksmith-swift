#if os(macOS) || os(Linux)
    @testable import MocksmithMacros
    import SwiftSyntaxMacros
    import SwiftSyntaxMacrosTestSupport
    import XCTest

    final class UnsupportedProtocolMacroTests: XCTestCase {
        private let macros: [String: Macro.Type] = ["Mockable": MockableMacro.self]

        private func assertDiagnostic(_ message: String, line: Int, column: Int, for declaration: String, file: StaticString = #filePath, at testLine: UInt = #line) {
            assertMacroExpansion(
                "@Mockable(.macro)\n\(declaration)",
                expandedSource: declaration,
                diagnostics: [DiagnosticSpec(message: message, line: line, column: column)],
                macros: macros,
                file: file,
                line: testLine
            )
        }

        func testReportsUnsupportedInheritance() {
            for access in ["", "private "] {
                assertDiagnostic(
                    "protocol 'Service' inherits '~Escapable', but non-escapable types are not supported",
                    line: 2, column: 19 + access.count, for: "\(access)protocol Service: ~Escapable {}"
                )
                assertDiagnostic(
                    "protocol 'Service' inherits 'DistributedActor', but distributed actors are not supported",
                    line: 2, column: 19 + access.count, for: "\(access)protocol Service: DistributedActor {}"
                )
            }
        }

        func testReportsNonescapableGenericParameter() {
            assertDiagnostic(
                "non-escapable types are not supported", line: 3, column: 5,
                for: "protocol Service {\n    func f<T: ~Escapable>(_ value: borrowing T)\n}"
            )
        }

        func testReportsDuplicatedAssociatedType() {
            assertDiagnostic(
                "associated type 'Item' is declared more than once", line: 4, column: 5,
                for: "protocol Service {\n    associatedtype Item\n    associatedtype Item\n}"
            )
        }

        func testReportsAssociatedTypeFixedToHiddenType() {
            assertDiagnostic(
                "the mock declares a type named 'Calls', which hides the one that this requirement uses; "
                    + "write it with its module or enclosing type, or use a type alias",
                line: 3, column: 31, for: "protocol Service {\n    associatedtype Item where Item == [Calls]\n}"
            )
        }

        func testReportsProtocolInsideFunction() {
            assertMacroExpansion(
                """
                func test() {
                    @Mockable(.macro)
                    protocol Service {}
                }
                """,
                expandedSource: """
                func test() {
                    protocol Service {}
                }
                """,
                diagnostics: [DiagnosticSpec(
                    message: "@Mockable cannot generate a usable mock for a protocol declared inside a function; declare it at the top level or in a type",
                    line: 2, column: 5
                )],
                macros: macros
            )
        }
    }
#endif
