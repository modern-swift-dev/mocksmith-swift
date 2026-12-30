import MocksmithGeneration
import SwiftSyntax

/// The names of types that a protocol's requirements mention, without backticks.
struct TypeNames {
    struct Qualified: Hashable {
        let base: String
        let name: String
        /// Whether the base is a module selector, as in `Core::Event`, which can't name a type.
        var isSelector = false

        /// The name as written, without backticks.
        var path: String {
            base + (isSelector ? "::" : ".") + name
        }
    }

    /// Names that Swift looks up outside the requirement, so neither its generic
    /// parameters nor names after a dot.
    private(set) var unqualified = Set<String>()
    private(set) var qualified = Set<Qualified>()

    /// Names written as members of `Self`.
    var membersOfSelf: Set<String> {
        Set(qualified.filter { $0.base == "Self" && !$0.isSelector }.map(\.name))
    }

    init(in declaration: ProtocolDeclSyntax) {
        let collector = TypeNameCollector(genericNames: [])
        collector.walk(declaration.attributes)
        if let requirements = declaration.genericWhereClause {
            collector.walk(requirements)
        }
        collector.walk(declaration.memberBlock)
        unqualified = collector.names.unqualified
        qualified = collector.names.qualified
    }

    /// The names that the type an alias stands for mentions.
    init(in alias: TypeAliasDeclSyntax) {
        let collector = TypeNameCollector(genericNames: genericParameterNames(alias))
        collector.walk(alias.initializer.value)
        self = collector.names
    }

    fileprivate init() {}

    fileprivate mutating func insert(_ name: String) {
        unqualified.insert(name)
    }

    fileprivate mutating func insert(_ name: Qualified) {
        qualified.insert(name)
    }
}

/// The generic parameters that a requirement declares.
private func genericParameterNames(_ declaration: some SyntaxProtocol) -> Set<String> {
    let parameters = declaration.asProtocol(WithGenericParametersSyntax.self)?.genericParameterClause?.parameters
    return Set((parameters ?? []).map { plainName($0.name.text) })
}

/// Whether an identifier names an attribute of the compiler, such as `@escaping`.
private func isCompilerAttribute(_ node: IdentifierTypeSyntax) -> Bool {
    node.parent?.is(AttributeSyntax.self) == true
        && (node.name.text == "Sendable" || node.name.text.first?.isUppercase != true)
}

private final class TypeNameCollector: SyntaxVisitor {
    var names = TypeNames()
    private var genericNames: Set<String>

    init(genericNames: Set<String>) {
        self.genericNames = genericNames
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: MemberBlockItemSyntax) -> SyntaxVisitorContinueKind {
        genericNames = genericParameterNames(node.decl)
        return .visitChildren
    }

    override func visitPost(_ node: MemberBlockItemSyntax) {
        genericNames = []
    }

    override func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
        if let module = node.moduleSelector?.moduleName {
            names.insert(TypeNames.Qualified(base: plainName(module.text), name: plainName(node.name.text), isSelector: true))
        } else if node.name.tokenKind != .keyword(.Self), !genericNames.contains(plainName(node.name.text)), !isCompilerAttribute(node) {
            names.insert(plainName(node.name.text))
        }
        return .visitChildren
    }

    override func visit(_ node: MemberTypeSyntax) -> SyntaxVisitorContinueKind {
        if let base = node.baseType.as(IdentifierTypeSyntax.self), base.genericArgumentClause == nil {
            names.insert(TypeNames.Qualified(base: plainName(base.name.text), name: plainName(node.name.text)))
        }
        return .visitChildren
    }
}

/// What to write before a type name so that it keeps its meaning.
enum TypeNameBase {
    /// `Self.`, for an alias of a protocol.
    case protocolType
    /// A module selector, such as `Core::`, which finds the module beside a type with its name.
    case module(String)
}

/// Writes type names with the module or type they belong to.
final class TypeQualifier: SyntaxRewriter {
    private let bases: [String: TypeNameBase]
    private let modules: Set<String>
    private var genericNames = Set<String>()

    /// - Parameters:
    ///   - bases: What to write before each unqualified name.
    ///   - modules: The modules that a type hides, so that `Core.Event` must be `Core::Event`.
    init(bases: [String: TypeNameBase], modules: Set<String>) {
        self.bases = bases
        self.modules = modules
    }

    func qualify(_ declaration: ProtocolDeclSyntax) -> ProtocolDeclSyntax {
        var declaration = declaration
        declaration.attributes = visit(declaration.attributes)
        declaration.genericWhereClause = declaration.genericWhereClause.map(visit)
        declaration.memberBlock = visit(declaration.memberBlock)
        return declaration
    }

    override func visit(_ node: MemberBlockItemSyntax) -> MemberBlockItemSyntax {
        genericNames = genericParameterNames(node.decl)
        defer { genericNames = [] }
        return super.visit(node)
    }

    override func visit(_ node: IdentifierTypeSyntax) -> TypeSyntax {
        let name = plainName(node.name.text)
        guard node.moduleSelector == nil, let base = bases[name], !genericNames.contains(name), !isCompilerAttribute(node) else {
            return super.visit(node)
        }
        switch base {
            case .protocolType:
                return TypeSyntax(MemberTypeSyntax(
                    leadingTrivia: node.leadingTrivia,
                    baseType: IdentifierTypeSyntax(name: .keyword(.Self)),
                    name: node.name.trimmed,
                    genericArgumentClause: node.genericArgumentClause.map(visit),
                    trailingTrivia: node.trailingTrivia
                ))
            case let .module(module):
                return selected(node.name, from: module, node.genericArgumentClause, replacing: node)
        }
    }

    override func visit(_ node: MemberTypeSyntax) -> TypeSyntax {
        guard let base = node.baseType.as(IdentifierTypeSyntax.self), base.moduleSelector == nil, base.genericArgumentClause == nil,
              case let module = plainName(base.name.text), modules.contains(module), !genericNames.contains(module) else {
            return super.visit(node)
        }
        return selected(node.name, from: module, node.genericArgumentClause, replacing: node)
    }

    private func selected(
        _ name: TokenSyntax,
        from module: String,
        _ arguments: GenericArgumentClauseSyntax?,
        replacing node: some SyntaxProtocol
    ) -> TypeSyntax {
        TypeSyntax(IdentifierTypeSyntax(
            leadingTrivia: node.leadingTrivia,
            moduleSelector: ModuleSelectorSyntax(moduleName: .identifier(escapedIdentifier(module))),
            name: name.trimmed,
            genericArgumentClause: arguments.map(visit),
            trailingTrivia: node.trailingTrivia
        ))
    }
}
