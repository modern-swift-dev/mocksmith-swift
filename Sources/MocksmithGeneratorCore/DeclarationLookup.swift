import MocksmithGeneration
import SwiftSyntax

/// One import that a source file makes at top level, including inside `#if`
/// clauses, whose conditions the generator cannot evaluate.
struct ImportedModule: Hashable {
    /// Without the backticks that may surround it, like every name here.
    let module: String
    /// The only declaration that a scoped import such as `import struct M.S` shows.
    let declaration: String?
    let isExported: Bool
    let isTestable: Bool

    init?(_ declaration: ImportDeclSyntax) {
        guard let module = declaration.path.first?.name.text else {
            return nil
        }
        self.module = plainName(module)
        self.declaration = declaration.importKindSpecifier == nil ? nil : declaration.path.last.map { plainName($0.name.text) }
        isExported = hasAttribute(named: "_exported", in: declaration.attributes)
        isTestable = hasAttribute(named: "testable", in: declaration.attributes)
    }

    init(module: String) {
        self.module = module
        declaration = nil
        isExported = false
        isTestable = false
    }
}

func importedModules(in statements: CodeBlockItemListSyntax) -> [ImportedModule] {
    importDeclarations(in: statements).compactMap(ImportedModule.init)
}

/// The top-level imports, including those inside `#if` clauses.
func importDeclarations(in statements: CodeBlockItemListSyntax) -> [ImportDeclSyntax] {
    statements.flatMap { item -> [ImportDeclSyntax] in
        if let declaration = item.item.as(ImportDeclSyntax.self) {
            return [declaration]
        }
        return item.item.as(IfConfigDeclSyntax.self)?.clauses.flatMap { clause in
            clause.elements?.as(CodeBlockItemListSyntax.self).map(importDeclarations) ?? []
        } ?? []
    }
}

/// From where a declaration can be used, in increasing order.
enum DeclarationVisibility: Comparable {
    case file
    case module
    case package
    case everywhere

    init(_ modifiers: DeclModifierListSyntax) {
        let names = Set(modifiers.map(\.name.text))
        if !names.isDisjoint(with: ["private", "fileprivate"]) {
            self = .file
        } else if !names.isDisjoint(with: ["public", "open"]) {
            self = .everywhere
        } else {
            self = names.contains("package") ? .package : .module
        }
    }
}

/// A top-level declaration that a type name can refer to.
struct DeclaredType: Hashable {
    enum Kind { case protocolDecl, alias, classDecl, other }

    let id: DeclarationID
    let kind: Kind
    let visibility: DeclarationVisibility
    let unit: Int

    init?(_ item: CodeBlockItemSyntax, module: String, unit: Int) {
        let kind: Kind
        switch item.item.as(DeclSyntax.self)?.as(DeclSyntaxEnum.self) {
            case .protocolDecl: kind = .protocolDecl
            case .typeAliasDecl: kind = .alias
            case .classDecl: kind = .classDecl
            case .structDecl,
                 .enumDecl,
                 .actorDecl: kind = .other
            default: return nil
        }
        guard let name = item.item.asProtocol(NamedDeclSyntax.self)?.name.text,
              let modifiers = item.item.asProtocol(WithModifiersSyntax.self)?.modifiers else {
            return nil
        }
        id = DeclarationID(module: module, name: plainName(name))
        self.kind = kind
        visibility = DeclarationVisibility(modifiers)
        self.unit = unit
    }
}

/// The names of the types declared at the top level of a file inside `#if`.
func declaredTypeNames(in conditional: IfConfigDeclSyntax) -> [String] {
    conditional.clauses.flatMap { clause in
        (clause.elements?.as(CodeBlockItemListSyntax.self) ?? []).flatMap { item -> [String] in
            if let nested = item.item.as(IfConfigDeclSyntax.self) {
                return declaredTypeNames(in: nested)
            }
            return DeclaredType(item, module: "", unit: 0).map { [$0.id.name] } ?? []
        }
    }
}
