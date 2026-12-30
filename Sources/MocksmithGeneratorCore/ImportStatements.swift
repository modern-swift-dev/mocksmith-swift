import MocksmithGeneration
import SwiftSyntax

/// Preserves import conditions without copying unrelated source declarations.
func importStatements(
    in statements: CodeBlockItemListSyntax,
    excluding module: String? = nil
) -> CodeBlockItemListSyntax {
    CodeBlockItemListSyntax(statements.compactMap { item -> CodeBlockItemSyntax? in
        if let declaration = item.item.as(ImportDeclSyntax.self) {
            return declaration.path.first.map { plainName($0.name.text) } == module ? nil : item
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

/// The access level that an import declares.
enum ImportAccess: String {
    case `default` = ""
    case `private`
    case `fileprivate`
    case `internal`
    case package
    case `public`

    init(_ declaration: ImportDeclSyntax) {
        self = declaration.modifiers.first.flatMap { Self(rawValue: $0.name.text) } ?? .default
    }

    /// An import without an access level is internal with `InternalImportsByDefault`,
    /// and public without it.
    func rank(internalByDefault: Bool) -> Int {
        switch self {
            case .private: 0
            case .fileprivate: 1
            case .internal: 2
            case .package: 3
            case .public: 4
            case .default: internalByDefault ? 2 : 4
        }
    }
}

/// The imports of one generated file, with one line for each module: the compiler
/// warns when a file imports a module with different access levels.
///
/// `InternalImportsByDefault` makes an import without an access level internal, so a
/// public mock could not mention its types. The generator cannot see whether the target
/// enables that feature, so an import that depends on it is generated under `#if`.
struct GeneratedImports {
    private struct Declared {
        let access: ImportAccess
        let isFromTarget: Bool
    }

    /// The widest access level of the file's mocks.
    private let mockAccess: AccessLevel
    /// The modules that some file of the target imports with less than public access.
    /// Without the feature, every import of these in the target must have an access level.
    private let restrictedModules: Set<String>
    /// Whether the signatures of public and package mocks could mention types from a module.
    private let isExposed: (String) throws -> Bool
    private var modules: [String: String] = [:]
    private var lines: [String: [Declared]] = [:]
    private var otherStatements: [(item: CodeBlockItemSyntax, isFromTarget: Bool)] = []

    init(mockAccess: AccessLevel, restrictedModules: Set<String>, isExposed: @escaping (String) throws -> Bool) {
        self.mockAccess = mockAccess
        self.restrictedModules = restrictedModules
        self.isExposed = isExposed
        insert(module: "Mocksmith")
    }

    func statements() throws -> [String] {
        let lines = try lines.map { path, declared in
            let module = modules[path] ?? path
            func statement(internalByDefault: Bool) throws -> String {
                let accesses = try declared.map { try access($0, of: module, internalByDefault: internalByDefault) }
                let widest = accesses.max { $0.rank(internalByDefault: internalByDefault) < $1.rank(internalByDefault: internalByDefault) }
                return Self.statement(path, widest ?? .default)
            }
            let otherwise = try statement(internalByDefault: false)
            let withInternalDefault = try statement(internalByDefault: true)
            // Both of these are internal with the feature.
            let internalStatements = [Self.statement(path, .default), Self.statement(path, .internal)]
            let isSame = internalStatements.contains(withInternalDefault) && internalStatements.contains(otherwise)
            return Self.conditional(withInternalDefault: isSame ? otherwise : withInternalDefault, otherwise: otherwise)
        }
        let others = try otherStatements.map { item, isFromTarget in
            func statement(internalByDefault: Bool) throws -> String {
                let accesses = try Dictionary(importDeclarations(in: [item]).map { declaration in
                    let declared = Declared(access: .init(declaration), isFromTarget: isFromTarget)
                    return try (declaration.trimmedDescription, access(declared, of: importedModule(declaration), internalByDefault: internalByDefault))
                }) { first, _ in first }
                return ImportAccessRewriter(accesses: accesses).rewrite(item).trimmedDescription
            }
            return try Self.conditional(withInternalDefault: statement(internalByDefault: true), otherwise: statement(internalByDefault: false))
        }
        return Set(lines + others).sorted()
    }

    /// Imports a module that the generated file itself needs.
    mutating func insert(module: String) {
        insert(escapedIdentifier(module), of: module, Declared(access: .default, isFromTarget: false))
    }

    mutating func insert(_ statements: CodeBlockItemListSyntax, fromTarget: Bool) {
        for item in statements {
            if let declaration = item.item.as(ImportDeclSyntax.self), declaration.attributes.isEmpty {
                let path = declaration.path.map { escapedIdentifier(plainName($0.name.text)) }.joined(separator: ".")
                insert(
                    [declaration.importKindSpecifier?.text, path].compactMap(\.self).joined(separator: " "),
                    of: importedModule(declaration), Declared(access: .init(declaration), isFromTarget: fromTarget)
                )
            } else {
                otherStatements.append((item, fromTarget))
            }
        }
    }

    private mutating func insert(_ path: String, of module: String, _ declared: Declared) {
        modules[path] = module
        lines[path, default: []].append(declared)
    }

    private func access(_ declared: Declared, of module: String, internalByDefault: Bool) throws -> ImportAccess {
        guard internalByDefault || restrictedModules.contains(module) else {
            return .default
        }
        guard ![.private, .fileprivate, .internal].contains(declared.access) else {
            return declared.access
        }
        // The target's own import is internal too, so its public protocols cannot need it.
        let isInternal = internalByDefault && declared.isFromTarget && declared.access == .default
        guard !isInternal, mockAccess != .internalAccess, try isExposed(module) else {
            return internalByDefault ? .default : .internal
        }
        return mockAccess == .package || declared.access == .package ? .package : .public
    }

    private static func statement(_ path: String, _ access: ImportAccess) -> String {
        (access == .default ? "" : access.rawValue + " ") + "import " + path
    }

    private static func conditional(withInternalDefault: String, otherwise: String) -> String {
        withInternalDefault == otherwise
            ? otherwise
            : "#if hasFeature(InternalImportsByDefault)\n\(withInternalDefault)\n#else\n\(otherwise)\n#endif"
    }
}

/// The modules that a file imports with less than public access.
func restrictedModules(in statements: CodeBlockItemListSyntax) -> [String] {
    importDeclarations(in: statements).filter { ![.default, .public].contains(ImportAccess($0)) }.map(importedModule)
}

private func importedModule(_ declaration: ImportDeclSyntax) -> String {
    declaration.path.first.map { plainName($0.name.text) } ?? ""
}

/// Gives imports another access level, unless their attributes decide it.
private final class ImportAccessRewriter: SyntaxRewriter {
    /// By the text of the import.
    private let accesses: [String: ImportAccess]

    init(accesses: [String: ImportAccess]) {
        self.accesses = accesses
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: ImportDeclSyntax) -> DeclSyntax {
        let isTestable = hasAttribute(named: "testable", in: node.attributes)
        guard let access = accesses[node.trimmedDescription], access != ImportAccess(node), !(isTestable && access == .public),
              !["_exported", "_implementationOnly"].contains(where: { hasAttribute(named: $0, in: node.attributes) }) else {
            return DeclSyntax(node)
        }
        var node = node
        let leadingTrivia = node.modifiers.first?.leadingTrivia ?? node.importKeyword.leadingTrivia
        if access == .default {
            node.modifiers = []
            node.importKeyword.leadingTrivia = leadingTrivia
        } else {
            node.modifiers = [DeclModifierSyntax(leadingTrivia: leadingTrivia, name: .identifier(access.rawValue), trailingTrivia: .space)]
            node.importKeyword.leadingTrivia = []
        }
        return DeclSyntax(node)
    }
}
