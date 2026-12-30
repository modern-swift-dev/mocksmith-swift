import SwiftSyntax

/// A module name as the build system spells it: without the backticks a source
/// file may write around it.
func unescapedName(_ token: TokenSyntax) -> String {
    token.identifier?.name ?? token.text
}

func importedModuleNames(in statements: CodeBlockItemListSyntax, exportedOnly: Bool) -> Set<String> {
    var names = Set<String>()
    for item in statements {
        if let declaration = item.item.as(ImportDeclSyntax.self) {
            if !exportedOnly || hasAttribute(named: "_exported", in: declaration.attributes),
               let name = declaration.path.first.map({ unescapedName($0.name) }) {
                names.insert(name)
            }
        } else if let conditional = item.item.as(IfConfigDeclSyntax.self) {
            for clause in conditional.clauses {
                if let nested = clause.elements?.as(CodeBlockItemListSyntax.self) {
                    names.formUnion(importedModuleNames(in: nested, exportedOnly: exportedOnly))
                }
            }
        }
    }
    return names
}

/// Preserves import conditions without copying unrelated source declarations.
func importStatements(
    in statements: CodeBlockItemListSyntax,
    excluding module: String? = nil
) -> CodeBlockItemListSyntax {
    CodeBlockItemListSyntax(statements.compactMap { item -> CodeBlockItemSyntax? in
        if let declaration = item.item.as(ImportDeclSyntax.self) {
            return declaration.path.first.map { unescapedName($0.name) } == module ? nil : item
        }
        guard var conditional = item.item.as(IfConfigDeclSyntax.self) else {
            return nil
        }
        var containsImports = false
        conditional.clauses = IfConfigClauseListSyntax(conditional.clauses.map { clause in
            var clause = clause
            let statements = clause.elements?.as(CodeBlockItemListSyntax.self) ?? []
            let imports = importStatements(in: statements, excluding: module)
            containsImports = containsImports || !imports.isEmpty
            clause.elements = .statements(imports)
            return clause
        })
        guard containsImports else {
            return nil
        }
        var result = item
        result.item = .decl(DeclSyntax(conditional))
        return result
    })
}

/// The imports of one generated file, with one line for each module: the compiler
/// warns when a file imports a module with different access levels.
///
/// `InternalImportsByDefault` makes an import without an access level internal, so a
/// public mock could not mention its types. The generator cannot see whether the target
/// enables that feature, so an import that depends on it is generated under `#if`.
struct GeneratedImports {
    private enum Access: String {
        case `default` = ""
        case `private`
        case `fileprivate`
        case `internal`
        case package
        case `public`

        /// The visibility an import has when `InternalImportsByDefault` is enabled.
        var rankWithInternalDefault: Int {
            switch self {
                case .private: 0
                case .fileprivate: 1
                case .internal,
                     .default: 2
                case .package: 3
                case .public: 4
            }
        }
    }

    private struct Line {
        var access: Access
        var accessWithInternalDefault: Access
    }

    /// Whether the file declares a public or package mock.
    private let isPublic: Bool
    private var lines: [String: Line] = [:]
    private var otherStatements = Set<String>()

    init(isPublic: Bool) {
        self.isPublic = isPublic
        // The mock's own conformances always use this import.
        let access: Access = isPublic ? .public : .default
        lines["Mocksmith"] = Line(access: access, accessWithInternalDefault: access)
    }

    var statements: [String] {
        let modules = lines.map { path, line in
            Self.conditional(
                withInternalDefault: Self.statement(path, line.accessWithInternalDefault),
                otherwise: Self.statement(path, line.access)
            )
        }
        return (modules + otherStatements).sorted()
    }

    /// Imports the module that declares an inherited protocol.
    mutating func insert(parentModule module: String) {
        insert(module, access: .default, fromTarget: false)
    }

    mutating func insert(_ statements: CodeBlockItemListSyntax, fromTarget: Bool) {
        for item in statements {
            if let declaration = item.item.as(ImportDeclSyntax.self), declaration.attributes.isEmpty {
                let path = [declaration.importKindSpecifier?.text, declaration.path.trimmedDescription].compactMap(\.self).joined(separator: " ")
                insert(path, access: declaration.modifiers.first.flatMap { Access(rawValue: $0.name.text) } ?? .default, fromTarget: fromTarget)
            } else {
                let source = item.trimmedDescription
                let spelledOut = PublicImportRewriter(viewMode: .sourceAccurate).rewrite(item).trimmedDescription
                otherStatements.insert(Self.conditional(withInternalDefault: isPublic && !fromTarget ? spelledOut : source, otherwise: source))
            }
        }
    }

    private mutating func insert(_ path: String, access: Access, fromTarget: Bool) {
        let accessWithInternalDefault: Access = if isPublic {
            // The target's own import is internal too, so its public protocols cannot need it.
            access == .default && !fromTarget ? .public : access
        } else {
            // An internal mock would leave a wider import unused.
            access == .public || access == .package ? .default : access
        }
        guard var line = lines[path] else {
            lines[path] = Line(access: access, accessWithInternalDefault: accessWithInternalDefault)
            return
        }
        if accessWithInternalDefault.rankWithInternalDefault > line.accessWithInternalDefault.rankWithInternalDefault {
            line.accessWithInternalDefault = accessWithInternalDefault
        }
        // Without the feature, an import with no access level is an error beside one that has it.
        if access != .default, line.access == .default || access.rankWithInternalDefault > line.access.rankWithInternalDefault {
            line.access = access
        }
        lines[path] = line
    }

    private static func statement(_ path: String, _ access: Access) -> String {
        (access == .default ? "" : access.rawValue + " ") + "import " + path
    }

    private static func conditional(withInternalDefault: String, otherwise: String) -> String {
        withInternalDefault == otherwise
            ? otherwise
            : "#if hasFeature(InternalImportsByDefault)\n\(withInternalDefault)\n#else\n\(otherwise)\n#endif"
    }
}

/// Spells out `public` on imports that have no access level.
private final class PublicImportRewriter: SyntaxRewriter {
    override func visit(_ node: ImportDeclSyntax) -> DeclSyntax {
        let fixedAccess = ["testable", "_exported", "_implementationOnly"]
        guard node.modifiers.isEmpty, !fixedAccess.contains(where: { hasAttribute(named: $0, in: node.attributes) }) else {
            return DeclSyntax(node)
        }
        var node = node
        node.modifiers = [DeclModifierSyntax(leadingTrivia: node.importKeyword.leadingTrivia, name: .keyword(.public), trailingTrivia: .space)]
        node.importKeyword.leadingTrivia = []
        return DeclSyntax(node)
    }
}
