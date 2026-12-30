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

        static let unsupportedShapes = [
            Case(requirement: "init<each T>(_ count: Int, _ values: repeat each T)", message: onePackMessage),
            Case(requirement: "init<each T>(_ values: repeat Array<each T>)", message: onePackMessage),
            Case(requirement: "subscript<each T>(_ index: Int, _ values: repeat each T) -> Int { get }", message: onePackMessage),
            Case(requirement: "subscript<each T>(_ values: (repeat each T)) -> Int { get }", message: onePackMessage),
            Case(requirement: "subscript<each T>(_ values: repeat Array<each T>) -> Int { get }", message: onePackMessage),
            Case(requirement: "subscript<each T>(_ index: Int) -> (repeat each T) { get }", message: onePackMessage),
            Case(requirement: "func f<each T>(_ values: (repeat each T))", message: onePackMessage),
            Case(requirement: "func f<each T, each U>(_ values: repeat each T) -> (repeat each U)", message: onePackMessage),
            Case(requirement: "func f<let N: Int>(_ value: Vector<N>)", message: integerGenericMessage),
            Case(requirement: "init<let N: Int>(_ value: Vector<N>)", message: integerGenericMessage),
            Case(requirement: "subscript<let N: Int>(_ value: Vector<N>) -> Int { get set }", message: integerGenericMessage),
            Case(requirement: "static func == (lhs: Self, rhs: Self) -> Bool", message: operatorMessage),
            Case(requirement: "static func < (lhs: Self, rhs: Self) -> Bool", message: operatorMessage),
            Case(requirement: "static func .+ (lhs: Self, rhs: Self) -> Self", message: operatorMessage),
            Case(requirement: "static prefix func - (value: Self) -> Int", message: operatorMessage),
            Case(requirement: "static prefix func ! (value: Self) -> Bool", message: operatorMessage),
            Case(requirement: "static postfix func ++ (value: Self) -> Int", message: operatorMessage),
            Case(requirement: "@MockNoncopyable var token: Token { borrow }", message: accessorMessage("borrow")),
            Case(requirement: "var name: String { borrow mutate }", message: accessorMessage("borrow")),
            Case(requirement: "@MockNoncopyable subscript(_ index: Int) -> Token { borrow }", message: accessorMessage("borrow")),
            Case(requirement: "var given: Int { get }", message: reservedNameMessage("given")),
            Case(requirement: "static var perform: Int { get set }", message: reservedNameMessage("perform")),
            Case(requirement: "var `given`: Int { get }", message: reservedNameMessage("given")),
            Case(requirement: "var _mocksmithDefaultPolicy: Int { get }", message: reservedNameMessage("_mocksmithDefaultPolicy")),
            Case(requirement: "var _genericMockRegistry: Int { get }", message: reservedNameMessage("_genericMockRegistry")),
            Case(requirement: "var Given: Int { get }", message: reservedNameMessage("Given")),
            Case(requirement: "var `MockState`: Int { get set }", message: reservedNameMessage("MockState")),
            Case(requirement: "static var StaticCalls: Int { get }", message: reservedNameMessage("StaticCalls")),
            Case(requirement: "func Perform(_ value: Int)", message: reservedNameMessage("Perform", kind: "method")),
            Case(requirement: "static func Verify() -> Int", message: reservedNameMessage("Verify", kind: "method")),
            Case(
                requirement: "func f(_ value: (some Hashable)?)",
                message: "opaque types nested inside a parameter type are not supported; use a generic parameter"
            )
        ]

        private static let onePackMessage = "parameter packs currently require one pack parameter"
        private static let integerGenericMessage = "integer generic parameters are not supported yet"
        private static let operatorMessage =
            "operator requirements are not supported; require a named method and implement the operator in a protocol extension"

        private static func accessorMessage(_ accessor: String) -> String {
            "'\(accessor)' accessors are not supported; a mock can only implement 'get' and 'set'"
        }

        private static func reservedNameMessage(_ name: String, kind: String = "property") -> String {
            "a \(kind) named '\(name)' conflicts with a member of the generated mock; rename the \(kind)"
        }

        @Test(arguments: unsupportedShapes) func `diagnoses unsupported requirement shapes`(_ value: Case) throws {
            #expect(try macroMessages(for: value.requirement) == [value.message])
            #expect(try pluginMessage(for: value.requirement) == value.message)
        }

        static let hiddenTypes = [
            Case(requirement: "func f(_ value: Calls)", message: hiddenTypeMessage("Calls")),
            Case(requirement: "func f() throws(Perform)", message: hiddenTypeMessage("Perform")),
            Case(requirement: "func f<T: Verify>(_ value: T)", message: hiddenTypeMessage("Verify")),
            Case(requirement: "func f<T>(_ value: T) where T: Sequence<Given>", message: hiddenTypeMessage("Given")),
            Case(requirement: "var value: [`MockState`?] { get }", message: hiddenTypeMessage("MockState")),
            Case(requirement: "subscript(_ value: OrderExpect.ID) -> Int { get }", message: hiddenTypeMessage("OrderExpect")),
            Case(requirement: "init(_ value: Self.Calls)", message: hiddenTypeMessage("Calls")),
            Case(requirement: "static func f(_ value: StaticCalls)", message: hiddenTypeMessage("StaticCalls")),
            Case(
                requirement: "associatedtype Given",
                message: "associated type 'Given' conflicts with a type that the mock declares; rename the associated type"
            )
        ]

        private static func hiddenTypeMessage(_ name: String) -> String {
            "the mock declares a type named '\(name)', which hides the one that this requirement uses; "
                + "write it with its module or enclosing type, or use a type alias"
        }

        @Test(arguments: hiddenTypes) func `diagnoses types that the mock's own types hide`(_ value: Case) throws {
            #expect(try macroMessages(for: value.requirement) == [value.message])
            #expect(try pluginMessage(for: value.requirement) == value.message)
        }

        static let objectiveCRequirements = [
            "func responds(to selector: Selector!) -> Bool",
            "var superclass: AnyClass? { get }",
            "var hash: String { get }",
            "func isEqual(_ number: Int) -> Bool",
            "func description() -> String",
            "static func hash() -> Int",
            "var hashValue: Int { get }",
            "func perform(_ selector: Selector!) -> Unmanaged<AnyObject>!",
            "func perform(_ selector: Selector!, with object: Any!) -> Unmanaged<AnyObject>!"
        ]

        @Test(arguments: objectiveCRequirements) func `diagnoses requirements that conflict with NSObject`(_ requirement: String) throws {
            let message = "this requirement conflicts with a member that the mock inherits from NSObject; rename the requirement"
            #expect(try macroMessages(for: requirement, in: "@objc protocol Service: NSObjectProtocol") == [message])
            #expect(try pluginMessage(for: requirement, in: "@objc protocol Service: NSObjectProtocol") == message)
        }

        /// `NSObject.init()` cannot throw, and Objective-C has another selector for one that can.
        @Test func `diagnoses a throwing Objective-C initializer without parameters`() throws {
            let message = "an '@objc' protocol cannot require a throwing 'init()' of an NSObject subclass; add a parameter to it"
            #expect(try macroMessages(for: "init() throws", in: "@objc protocol Service: NSObjectProtocol") == [message])
            #expect(try pluginMessage(for: "init() throws", in: "@objc protocol Service: NSObjectProtocol") == message)
        }

        /// Without `@objc`, requirements have no selectors that could conflict. The others
        /// have selectors that differ from the names of the `NSObject` members.
        @Test(arguments: [
            ("protocol", "func isEqual(_ number: Int) -> Bool"),
            ("protocol", "func description() -> String"),
            ("protocol", "static func hashValue() -> Int"),
            ("@objc protocol", "func perform(_ number: Int)"),
            ("@objc protocol", "static func hashValue() -> Int"),
            ("protocol", "init() throws"),
            ("@objc protocol", "init(id: Int) throws")
        ])
        func `accepts requirements that only share a name with NSObject`(kind: String, requirement: String) throws {
            let source = Parser.parse(source: "\(kind) Service: NSObjectProtocol { \(requirement) }")
            let declaration = try #require(source.statements.first?.item.as(ProtocolDeclSyntax.self))
            let context = BasicMacroExpansionContext(lexicalContext: [])
            #expect(try MockableMacro.expansion(of: "@Mockable(.macro)", providingPeersOf: declaration, in: context).count == 1)
            #expect(context.diagnostics.isEmpty)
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

        private func macroMessages(for requirement: String, in header: String = "protocol Service: ~Copyable") throws -> [String] {
            let source = Parser.parse(source: "\(header) {\n    \(requirement)\n}")
            let declaration = try #require(source.statements.first?.item.as(ProtocolDeclSyntax.self))
            let context = BasicMacroExpansionContext(lexicalContext: [])
            #expect(try MockableMacro.expansion(of: "@Mockable(.macro)", providingPeersOf: declaration, in: context).isEmpty)
            let requirements = Set(declaration.memberBlock.members.map(\.decl.id))
            #expect(context.diagnostics.allSatisfy { requirements.contains($0.node.id) })
            return context.diagnostics.map(\.message)
        }

        private func pluginMessage(for requirement: String, in header: String = "protocol Service: ~Copyable") throws -> String? {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let source = directory.appendingPathComponent("Service.swift")
            try Data("@Mockable \(header) {\n    \(requirement)\n}\n".utf8).write(to: source)
            let arguments = try Arguments([
                "--output-directory", directory.appendingPathComponent("Generated").path,
                "--cache", directory.appendingPathComponent("cache.json").path,
                "--target-module", "App", "--output", source.path, "Service.generated.swift", "--module", "App", source.path
            ])
            let error = try #require(throws: GeneratorError.self) { try generate(arguments) }
            guard case let .source(location, message) = error else {
                return nil
            }
            // The requirement, not the protocol.
            #expect(location.line == 2)
            return message
        }
    }
#endif
