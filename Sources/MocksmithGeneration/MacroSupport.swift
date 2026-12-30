import Foundation
import SwiftSyntax

private func hasAvailabilityAttribute(_ attributes: AttributeListSyntax) -> Bool {
    attributes.contains { element in
        guard let attribute = element.as(AttributeSyntax.self) else {
            return false
        }
        return attribute.attributeName.trimmedDescription.split(separator: ".").last == "available"
    }
}

func hasAttribute(named expected: String, in attributes: AttributeListSyntax) -> Bool {
    attributes.contains { element in
        guard let attribute = element.as(AttributeSyntax.self) else {
            return false
        }
        return attribute.attributeName.trimmedDescription.split(separator: ".").last == Substring(expected)
    }
}

func availabilityAttributes(_ attributes: AttributeListSyntax) -> String {
    attributes.compactMap { element -> String? in
        guard let attribute = element.as(AttributeSyntax.self),
              attribute.attributeName.trimmedDescription.split(separator: ".").last == "available" else {
            return nil
        }
        return attribute.trimmedDescription
    }.joined(separator: "\n")
}

func witnessAttributePrefix(_ attributes: AttributeListSyntax, indentation: String) -> String {
    let values = attributes.compactMap { element -> String? in
        guard let attribute = element.as(AttributeSyntax.self) else {
            return nil
        }
        let name = attribute.attributeName.trimmedDescription.split(separator: ".").last.map(String.init) ?? ""
        guard !["available", "MockNoncopyable"].contains(name) else {
            return nil
        }
        return indentation + attribute.trimmedDescription
    }
    return values.isEmpty ? "" : values.joined(separator: "\n") + "\n"
}

/// The name of a type without the module or type before it, as in `Core.Name` and `Core::Name`.
package func simpleName(_ text: String) -> String {
    text.split { $0 == "." || $0 == ":" }.last.map(String.init) ?? text
}

/// The parameters of a function, initializer, or subscript.
func declaredParameters(of declaration: DeclSyntax) -> [FunctionParameterSyntax] {
    if let function = declaration.as(FunctionDeclSyntax.self) {
        return Array(function.signature.parameterClause.parameters)
    }
    if let initializer = declaration.as(InitializerDeclSyntax.self) {
        return Array(initializer.signature.parameterClause.parameters)
    }
    if let subscriptDecl = declaration.as(SubscriptDeclSyntax.self) {
        return Array(subscriptDecl.parameterClause.parameters)
    }
    return []
}

/// The types a protocol inherits, written in its inheritance clause or, with the
/// same meaning, as `where Self: P`.
package func inheritedTypes(of protocolDecl: ProtocolDeclSyntax) -> [TypeSyntax] {
    let inherited = protocolDecl.inheritanceClause?.inheritedTypes.map(\.type) ?? []
    return inherited + (protocolDecl.genericWhereClause?.requirements ?? []).compactMap(typeInheritedBySelf)
}

/// The type `P` of a `Self: P` requirement, or nil for any other requirement.
package func typeInheritedBySelf(_ requirement: GenericRequirementSyntax) -> TypeSyntax? {
    guard let conformance = requirement.requirement.as(ConformanceRequirementSyntax.self),
          conformance.leftType.as(IdentifierTypeSyntax.self)?.name.tokenKind == .keyword(.Self) else {
        return nil
    }
    return conformance.rightType
}

/// Whether a node mentions `Self` itself, rather than as the base of an
/// associated type such as `Self.Element`.
func mentionsSelf(_ node: some SyntaxProtocol) -> Bool {
    let finder = SelfReferenceFinder(viewMode: .sourceAccurate)
    finder.walk(node)
    return finder.found
}

private final class SelfReferenceFinder: SyntaxVisitor {
    var found = false

    override func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
        if node.name.tokenKind == .keyword(.Self), node.parent?.is(MemberTypeSyntax.self) != true {
            found = true
        }
        return .visitChildren
    }
}

/// The first of `names` that a node mentions as a type of the mock's scope: on its own
/// or as a member of `Self`, without a module.
func unqualifiedType(named names: Set<String>, in node: some SyntaxProtocol) -> String? {
    let finder = UnqualifiedTypeFinder(names: names)
    finder.walk(node)
    return finder.found
}

private final class UnqualifiedTypeFinder: SyntaxVisitor {
    private let names: Set<String>
    private(set) var found: String?

    init(names: Set<String>) {
        self.names = names
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
        if node.moduleSelector == nil {
            check(node.name)
        }
        return .visitChildren
    }

    override func visit(_ node: MemberTypeSyntax) -> SyntaxVisitorContinueKind {
        if node.baseType.as(IdentifierTypeSyntax.self)?.name.tokenKind == .keyword(.Self) {
            check(node.name)
        }
        return .visitChildren
    }

    private func check(_ token: TokenSyntax) {
        let name = plainName(token.text)
        if found == nil, names.contains(name) {
            found = name
        }
    }
}

/// Detects a `set` requirement by token, so a getter effect such as
/// `throws(OffsetError)` cannot be mistaken for a setter.
package func hasSetter(_ block: AccessorBlockSyntax?) -> Bool {
    guard let block, case let .accessors(accessors) = block.accessors else {
        return false
    }
    return accessors.contains { $0.accessorSpecifier.tokenKind == .keyword(.set) }
}

/// The first accessor other than `get` and `set`, such as `borrow` or `mutate`,
/// which a computed mock accessor cannot satisfy.
func unsupportedAccessor(_ block: AccessorBlockSyntax?) -> String? {
    guard let block, case let .accessors(accessors) = block.accessors else {
        return nil
    }
    return accessors.map(\.accessorSpecifier).first {
        $0.tokenKind != .keyword(.get) && $0.tokenKind != .keyword(.set)
    }?.text
}

/// Finds a `~Copyable` suppression anywhere in a declaration without
/// serializing it, so the check is structural and cheap.
func containsNoncopyableSuppression(_ node: some SyntaxProtocol) -> Bool {
    containsSuppression(of: "Copyable", in: node)
}

func containsSuppression(of name: String, in node: some SyntaxProtocol) -> Bool {
    let finder = SuppressionFinder(name: name)
    finder.walk(node)
    return finder.found
}

/// Returns whether a requirement is transient: marked `@MockNoncopyable`
/// or mentioning `~Copyable` in its signature.
func isTransientRequirement(_ declaration: some WithAttributesSyntax) -> Bool {
    hasAttribute(named: "MockNoncopyable", in: declaration.attributes)
        || containsNoncopyableSuppression(declaration)
}

private final class SuppressionFinder: SyntaxVisitor {
    let name: String
    var found = false

    init(name: String) {
        self.name = name
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: SuppressedTypeSyntax) -> SyntaxVisitorContinueKind {
        let name = node.type.as(IdentifierTypeSyntax.self)?.name.text
            ?? node.type.as(MemberTypeSyntax.self)?.name.text
        if name == self.name {
            found = true
        }
        return .skipChildren
    }
}

/// The accessor as the mock class declares it. `mutating` and `nonmutating`
/// describe value-type conformers and are not valid on a class accessor.
func accessorHeader(_ accessor: AccessorDeclSyntax, replacements: [String: String], mockType: String) -> String {
    var copy = accessor
    copy.body = nil
    copy.attributes = []
    copy.modifiers = []
    return rewriteType(copy, replacements: replacements, mockType: mockType)
}

/// Effects declared on a requirement, read structurally rather than from the
/// trimmed text of the effect specifiers. `throws(Never)` means nonthrowing.
struct DeclaredEffects {
    let isAsync: Bool
    let isThrowing: Bool
    let isRethrows: Bool
    let typedError: String?

    init(_ effects: some EffectSpecifiersSyntax?, replacements: [String: String], mockType: String) {
        let throwsClause = effects?.throwsClause
        let error = throwsClause?.type.map { rewriteType($0, replacements: replacements, mockType: mockType) }
        isAsync = effects?.asyncSpecifier != nil
        isThrowing = throwsClause != nil && error.map(isNever) != true
        isRethrows = throwsClause?.throwsSpecifier.tokenKind == .keyword(.rethrows)
        typedError = isThrowing ? typedErrorName(error) : nil
    }
}

/// Async answers start on the caller's actor, so arguments that aren't `Sendable` never leave it.
func answerIsolation(isAsync: Bool) -> String {
    isAsync ? "nonisolated(nonsending) " : ""
}

/// Names a member in errors and messages as Swift does, such as `fetch(id:)`, without backticks and
/// escaped for a string literal. A member without parameters keeps its plain name.
func memberDisplayName(_ name: String, labels: [String]) -> String {
    let arguments = labels.isEmpty ? "" : "(" + labels.map { "\(plainName($0)):" }.joined() + ")"
    return escapedForStringLiteral(plainName(name) + arguments)
}

/// The argument that lets a nonthrowing instance witness fall back to the mock's default policy. The
/// runtime decides from the member's real result type, which type aliases and associated types hide here.
func defaultResultArgument(channel: String) -> String {
    ", unstubbed: \(channel)._mocksmithDefaultResult(self._mocksmithDefaultPolicy)"
}

/// The capture list of an in-order closure that reads a channel. Without it the closure would capture the
/// whole expectation value, including the `InOrder` that stores the closure. A registry channel is a local
/// constant and needs no capture list.
func orderCapture(usesRegistry: Bool) -> String {
    usesRegistry ? "" : "[_mocksmithMock] "
}

/// The statement with which an in-order helper adds its expectation. `source` is the arguments that
/// name the mock, and a requirement whose arguments are not recorded has no `matcher`.
func orderAppend(source: String, displayName: String, channel: String, usesRegistry: Bool, matcher: String?) -> String {
    let capture = orderCapture(usesRegistry: usesRegistry)
    let matching = matcher.map { ", matching: \($0)" } ?? ""
    return """
    _mocksmithOrder._append(
        \(source),
        member: "\(displayName)",
        isRecorded: { \(capture)sequence in \(channel).matchesInvocation(sequence: sequence) },
        matches: { \(capture)sequence in \(channel).matchesInvocation(sequence: sequence\(matching)) },
        markVerified: { \(capture)sequence in \(channel)._mocksmithMarkVerified(sequence: sequence) }
    )
    """
}

/// The explicit error type of a `throws(E)` clause, or nil for untyped throws. `Error` alone
/// may name a type of the user, so it is handled as an explicit type.
private func typedErrorName(_ type: String?) -> String? {
    guard let type else {
        return nil
    }
    let existential = unparenthesized(TypeSyntax("\(raw: type)")).as(SomeOrAnyTypeSyntax.self)
    return existential.map { isSwiftType("Error", $0.constraint) } == true ? nil : type
}

private func isNever(_ type: String) -> Bool {
    isSwiftType("Never", unparenthesized(TypeSyntax("\(raw: type)")))
}

/// Whether a type is spelled as the one of Swift with this name, with or without its module.
private func isSwiftType(_ name: String, _ type: TypeSyntax) -> Bool {
    if let identifier = type.as(IdentifierTypeSyntax.self) {
        return identifier.name.text == name && (identifier.moduleSelector.map { $0.moduleName.text == "Swift" } ?? true)
    }
    let member = type.as(MemberTypeSyntax.self)
    return member?.name.text == name && member?.baseType.as(IdentifierTypeSyntax.self)?.name.text == "Swift"
}

/// The clause that rethrows an error of the type a witness declares. Swift warns about a cast
/// to its own `Error`, which always succeeds, unless the value is of type `Any`.
func typedErrorCatch(_ typedError: String) -> String {
    typedError == "Error"
        ? "catch where error as Any is Error { throw error as Any as! Error }"
        : "catch let error as \(typedError) { throw error }"
}

package func stableIdentifier(_ text: String) -> String {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in text.utf8 {
        hash ^= UInt64(byte)
        hash &*= 1_099_511_628_211
    }
    return String(hash, radix: 16)
}

func objectIdentifierList(_ types: [String]) -> String {
    let values = types.map { "Swift::ObjectIdentifier(\($0).self)" }
    return "[\(values.joined(separator: ", "))]"
}

/// The type a mock records for a declared parameter. The `@escaping`
/// attribute only describes how the witness receives the value, and an
/// `@autoclosure` parameter records the value its closure produces.
func recordedParameterType(_ type: TypeSyntax) -> TypeSyntax {
    guard var attributed = type.as(AttributedTypeSyntax.self) else {
        return recordedType(type)
    }
    if hasAttribute(named: "autoclosure", in: attributed.attributes),
       let function = attributed.baseType.as(FunctionTypeSyntax.self) {
        return recordedType(function.returnClause.type)
    }
    attributed.attributes = attributed.attributes.filter { element in
        guard let attribute = element.as(AttributeSyntax.self) else {
            return true
        }
        return attribute.attributeName.trimmedDescription != "escaping"
    }
    return recordedType(TypeSyntax(attributed))
}

/// The type a mock records for a declared parameter, result, or property.
/// Specifiers such as `inout`, `borrowing`, `consuming`, `sending`, and
/// `isolated` only describe how the witness passes the value, and an
/// implicitly unwrapped optional is only valid as a declaration's own type,
/// so generic arguments spell it as a plain optional. Witnesses keep both.
func recordedType(_ type: TypeSyntax) -> TypeSyntax {
    if var attributed = type.as(AttributedTypeSyntax.self) {
        attributed.specifiers = []
        guard attributed.attributes.isEmpty, attributed.lateSpecifiers.isEmpty else {
            return TypeSyntax(attributed)
        }
        return recordedType(attributed.baseType)
    }
    guard let unwrapped = type.as(ImplicitlyUnwrappedOptionalTypeSyntax.self) else {
        return type
    }
    return TypeSyntax(OptionalTypeSyntax(wrappedType: unwrapped.wrappedType))
}

/// Whether a type is spelled as Swift's `Void`, which an associated type can hide.
func isVoidType(_ type: TypeSyntax, replacements: [String: String]) -> Bool {
    (replacements["Void"] == nil || type.as(IdentifierTypeSyntax.self)?.moduleSelector != nil) && isVoidType(type)
}

private func isVoidType(_ type: TypeSyntax) -> Bool {
    if let attributed = type.as(AttributedTypeSyntax.self) {
        return isVoidType(attributed.baseType)
    }
    if let tuple = type.as(TupleTypeSyntax.self) {
        if tuple.elements.isEmpty {
            return true
        }
        if tuple.elements.count == 1, let element = tuple.elements.first {
            return isVoidType(element.type)
        }
        return false
    }
    return isSwiftType("Void", type)
}

/// Whether a parameter spells `some` anywhere but as its whole type, such as
/// `[some P]` or `(some P)?`. Only a whole opaque type becomes a generic parameter.
func hasNestedOpaqueType(_ type: TypeSyntax) -> Bool {
    let recorded = unparenthesized(recordedParameterType(type))
    let nested = recorded.as(SomeOrAnyTypeSyntax.self).map { Syntax($0.constraint) } ?? Syntax(recorded)
    return nested.tokens(viewMode: .sourceAccurate).contains { $0.tokenKind == .keyword(.some) }
}

private func unparenthesized(_ type: TypeSyntax) -> TypeSyntax {
    guard let tuple = type.as(TupleTypeSyntax.self), tuple.elements.count == 1, let element = tuple.elements.first,
          element.firstName == nil else {
        return type
    }
    return unparenthesized(element.type)
}

func opaqueParameterType(
    _ type: TypeSyntax,
    position: Int,
    replacements: [String: String],
    mockType: String
) -> (name: String, constraint: String)? {
    guard let opaque = unparenthesized(recordedParameterType(type)).as(SomeOrAnyTypeSyntax.self),
          opaque.someOrAnySpecifier.tokenKind == .keyword(.some) else {
        return nil
    }
    return ("_MockOpaque\(position)", rewriteType(opaque.constraint, replacements: replacements, mockType: mockType))
}

/// Replaces a parameter's whole opaque type with the generic parameter that
/// stands for it, keeping ownership specifiers.
func replacingOpaqueType(_ type: TypeSyntax, with name: String) -> TypeSyntax {
    guard var attributed = type.as(AttributedTypeSyntax.self) else {
        return TypeSyntax(IdentifierTypeSyntax(name: .identifier(name)))
    }
    attributed.baseType = replacingOpaqueType(attributed.baseType, with: name)
    return TypeSyntax(attributed)
}

/// The function type of an `@autoclosure` parameter.
func autoclosureType(_ type: TypeSyntax) -> FunctionTypeSyntax? {
    guard let attributed = type.as(AttributedTypeSyntax.self), hasAttribute(named: "autoclosure", in: attributed.attributes) else {
        return nil
    }
    return attributed.baseType.as(FunctionTypeSyntax.self)
}

/// Returns whether a type is spelled as a function, which hides nothing but a
/// function behind a type alias.
func isFunctionType(_ type: TypeSyntax) -> Bool {
    if let attributed = type.as(AttributedTypeSyntax.self) {
        return isFunctionType(attributed.baseType)
    }
    if let tuple = type.as(TupleTypeSyntax.self), tuple.elements.count == 1, let element = tuple.elements.first {
        return isFunctionType(element.type)
    }
    return type.is(FunctionTypeSyntax.self)
}

/// The type of a nonescaping closure that a mock forwards without recording it.
/// `sending` and `borrowing` only describe how the witness receives the closure.
func forwardedClosureType(_ type: TypeSyntax) -> TypeSyntax {
    guard var attributed = type.as(AttributedTypeSyntax.self) else {
        return type
    }
    attributed.specifiers = attributed.specifiers.filter { !$0.is(SimpleTypeSpecifierSyntax.self) }
    return TypeSyntax(attributed)
}

/// Variadic and `inout` closures are values that may escape.
func isNonescapingClosure(_ parameter: FunctionParameterSyntax) -> Bool {
    parameter.ellipsis == nil && !hasSpecifier(.inout, in: parameter.type) && isNonescapingClosure(parameter.type)
}

func hasSpecifier(_ specifier: Keyword, in type: TypeSyntax) -> Bool {
    type.as(AttributedTypeSyntax.self)?.specifiers.contains {
        $0.as(SimpleTypeSpecifierSyntax.self)?.specifier.tokenKind == .keyword(specifier)
    } ?? false
}

/// Only a directly spelled function parameter is implicitly nonescaping.
/// Optional functions and functions inside containers are ordinary stored values,
/// and an `@autoclosure` is recorded as the value it produces.
private func isNonescapingClosure(_ type: TypeSyntax) -> Bool {
    if let attributed = type.as(AttributedTypeSyntax.self) {
        return !hasAttribute(named: "escaping", in: attributed.attributes)
            && !hasAttribute(named: "autoclosure", in: attributed.attributes)
            && isNonescapingClosure(attributed.baseType)
    }
    if let tuple = type.as(TupleTypeSyntax.self), tuple.elements.count == 1,
       let element = tuple.elements.first {
        return isNonescapingClosure(element.type)
    }
    return type.is(FunctionTypeSyntax.self)
}

/// Replaces generic parameter names by position, so declarations that differ only in those names compare equal.
func canonicalizeGenerics(_ names: [String], in source: String) -> String {
    names.enumerated().reduce(source) { result, name in
        result.replacingOccurrences(
            of: "\\b\(NSRegularExpression.escapedPattern(for: name.element))\\b",
            with: "_Generic\(name.offset)",
            options: .regularExpression
        )
    }
}

/// Count-only helpers take no matchers, but keep argument labels to tell overloads apart.
func countOnlyLabels(_ parameters: [ParameterInfo]) -> [String] {
    parameters.filter { $0.external != "_" }.map { "\($0.external) _: Swift::Void = ()" }
}

func rewriteType(_ syntax: some SyntaxProtocol, replacements: [String: String], mockType: String) -> String {
    // Only the rewritten text is used; rebuilding the enclosing declaration is unnecessary.
    TypeReferenceRewriter(replacements: replacements, mockType: mockType)
        .rewrite(syntax, detach: true).trimmedDescription
}

private final class TypeReferenceRewriter: SyntaxRewriter {
    /// Keyed by plain name, since either spelling refers to the same type.
    let replacements: [String: String]
    let mockType: String

    init(replacements: [String: String], mockType: String) {
        self.replacements = replacements
        self.mockType = mockType
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: IdentifierTypeSyntax) -> TypeSyntax {
        var node = node
        // A name with a module selector is never an associated type.
        if node.moduleSelector == nil, let replacement = replacements[plainName(node.name.text)] ?? (node.name.text == "Self" ? mockType : nil) {
            node.name = .identifier(replacement, leadingTrivia: node.name.leadingTrivia, trailingTrivia: node.name.trailingTrivia)
        }
        return super.visit(node)
    }

    override func visit(_ node: FunctionParameterSyntax) -> FunctionParameterSyntax {
        var result = super.visit(node)
        // A function that replaces an associated type is a value like any other.
        guard node.ellipsis == nil, !hasSpecifier(.inout, in: node.type) else {
            return result
        }
        if isReplacedWithFunction(node.type) {
            result.type = "@escaping \(result.type)"
        } else if let declared = node.type.as(AttributedTypeSyntax.self), isReplacedWithFunction(declared.baseType),
                  var attributed = result.type.as(AttributedTypeSyntax.self) {
            attributed.attributes.append(.attribute("@escaping "))
            result.type = TypeSyntax(attributed)
        }
        return result
    }

    private func isReplacedWithFunction(_ type: TypeSyntax) -> Bool {
        let name = type.as(IdentifierTypeSyntax.self)?.name ?? type.as(MemberTypeSyntax.self).flatMap { member in
            member.baseType.trimmedDescription == "Self" ? member.name : nil
        }
        guard let replacement = name.flatMap({ replacements[plainName($0.text)] }), replacement.hasPrefix("(") else {
            return false
        }
        return isNonescapingClosure(TypeSyntax("\(raw: replacement)"))
    }

    override func visit(_ node: MemberTypeSyntax) -> TypeSyntax {
        if let base = node.baseType.as(IdentifierTypeSyntax.self), base.name.text == "Self",
           let replacement = replacements[plainName(node.name.text)] {
            return TypeSyntax(IdentifierTypeSyntax(
                leadingTrivia: node.leadingTrivia,
                name: .identifier(replacement),
                genericArgumentClause: node.genericArgumentClause,
                trailingTrivia: node.trailingTrivia
            ))
        }
        // Rewriting the base preserves member names such as T.Element.
        return super.visit(node)
    }
}
