#if os(macOS) || os(Linux)
    import Foundation
    import MocksmithGeneratorCore
    @testable import MocksmithMacros
    import SwiftParser
    import SwiftSyntax
    import SwiftSyntaxMacroExpansion
    import Testing

    /// Requirements Mocksmith cannot mock must be named by a diagnostic in both generation modes,
    /// never reach the compiler as broken generated code.
    struct UnsupportedRequirementTests {
        struct Case: CustomTestStringConvertible {
            let requirement: String
            let message: String
            var testDescription: String {
                requirement
            }
        }

        static let noncopyableCases = [
            Case(
                requirement: "@MockNoncopyable func f(_ text: borrowing String, _ token: consuming Token)",
                message: borrowingMessage
            ),
            Case(requirement: "func f(_ value: borrowing some ~Copyable, count: Int)", message: borrowingMessage),
            Case(requirement: "func f(_ value: consuming some ~Copyable, count: Int)", message: genericMethodMessage),
            Case(requirement: "@MockNoncopyable func f(_ key: some Hashable, token: consuming Token)", message: genericMethodMessage),
            Case(requirement: "@MockNoncopyable subscript(_ key: some Hashable) -> Token { get set }", message: genericSubscriptMessage),
            Case(requirement: "@MockNoncopyable subscript(_ key: some Hashable, index: Int) -> Token { get }", message: genericSubscriptMessage),
            Case(requirement: "@MockNoncopyable func f<each T>(_ values: repeat each T)", message: packMessage),
            Case(requirement: "@MockNoncopyable subscript<each T>(_ values: repeat each T) -> Token { get }", message: packMessage)
        ]

        private static let borrowingMessage = "a noncopyable requirement cannot combine a borrowing parameter with other parameters; "
            + "remove 'borrowing' if the parameter is copyable, or use a single wrapper parameter"
        private static let genericMethodMessage = "generic multiargument noncopyable requirements are not supported yet; use a named wrapper parameter"
        private static let genericSubscriptMessage = "generic multiargument noncopyable subscripts cannot form a transient argument aggregate"
        private static let packMessage = "parameter packs are not supported on noncopyable requirements; remove @MockNoncopyable if every type is copyable"

        @Test(arguments: noncopyableCases) func `diagnoses unsupported noncopyable requirements`(_ value: Case) throws {
            #expect(try macroMessages(for: value.requirement) == [value.message])
            #expect(try pluginMessage(for: value.requirement) == value.message)
        }

        static let noncopyableOverloads = [
            Case(
                requirement: "@MockNoncopyable func open(_ path: String) -> Token; @MockNoncopyable func open(_ descriptor: Int) -> Token",
                message: overloadMessage("argument labels or result type")
            ),
            Case(
                requirement: "@MockNoncopyable init(_ token: consuming Token); @MockNoncopyable init(_ socket: consuming Socket)",
                message: overloadMessage("argument labels")
            ),
            Case(
                requirement: "init<T: ~Copyable>(_ t: consuming T); init(_ t: borrowing some ~Copyable)",
                message: overloadMessage("argument labels")
            )
        ]

        private static func overloadMessage(_ difference: String) -> String {
            "generated helpers for this noncopyable requirement conflict with another requirement; "
                + "they verify calls without recording arguments, so overloads must differ in \(difference)"
        }

        @Test(arguments: noncopyableOverloads) func `diagnoses noncopyable overloads that count-only helpers cannot tell apart`(_ value: Case) throws {
            #expect(try macroMessages(for: value.requirement) == [value.message, value.message])
            #expect(try pluginMessage(for: value.requirement) == value.message)
        }

        static let overloads = [
            Case(
                requirement: "init(value: Int); init(value: inout Int)",
                message: "generated helpers for this requirement conflict with another requirement; "
                    + "overloads must differ in parameter labels or recorded parameter types"
            ),
            Case(
                requirement: "var value: Int { get }; func value() -> String",
                message: "generated helpers for this requirement conflict with a property or method of the same name; rename one of them"
            ),
            Case(
                requirement: "func load<T>(_ value: T) -> Int; func load<U>(_ value: U) async -> Int",
                message: overloadsMessage
            ),
            Case(
                requirement: "subscript(_ value: Int) -> Int { get }; subscript<T>(_ value: Int) -> T { get }; subscript(_ value: Int) -> Int { get throws }",
                message: overloadsMessage
            )
        ]

        private static let overloadsMessage = "generated helpers for this requirement conflict with another requirement; "
            + "overloads must differ in parameter labels, recorded parameter types, or only in return type"

        @Test(arguments: overloads) func `diagnoses overloads whose helpers would be identical`(_ value: Case) throws {
            #expect(try macroMessages(for: value.requirement) == [value.message, value.message])
            #expect(try pluginMessage(for: value.requirement) == value.message)
        }

        /// Only the overloads that share a result type conflict; `returning:` selects the third.
        @Test func `leaves overloads with their own result type out of a conflict`() throws {
            #expect(try macroMessages(for: "func load() -> Int; func load() async -> Int; func load() -> String").count == 2)
        }

        private func macroMessages(for requirement: String) throws -> [String] {
            let source = Parser.parse(source: "protocol Service: ~Copyable {\n    \(requirement)\n}")
            let declaration = try #require(source.statements.first?.item.as(ProtocolDeclSyntax.self))
            let context = BasicMacroExpansionContext(lexicalContext: [])
            #expect(try MockableMacro.expansion(of: "@Mockable(.macro)", providingPeersOf: declaration, in: context).isEmpty)
            let requirements = Set(declaration.memberBlock.members.map(\.decl.id))
            #expect(context.diagnostics.allSatisfy { requirements.contains($0.node.id) })
            return context.diagnostics.map(\.message)
        }

        private func pluginMessage(for requirement: String) throws -> String? {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let source = directory.appendingPathComponent("Service.swift")
            try Data("@Mockable protocol Service: ~Copyable {\n    \(requirement)\n}\n".utf8).write(to: source)
            let arguments = try Arguments([
                "--output-directory", directory.appendingPathComponent("Generated").path,
                "--cache", directory.appendingPathComponent("cache.json").path,
                "--target-module", "App", "--output", source.path, "Service.generated.swift", "--module", "App", source.path
            ])
            let error = try #require(throws: GeneratorError.self) { try generate(arguments) }
            guard case let .source(_, message) = error else {
                return nil
            }
            return message
        }
    }
#endif
