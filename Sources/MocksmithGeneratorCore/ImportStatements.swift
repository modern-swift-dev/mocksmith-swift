import SwiftSyntax

func importedModuleNames(in statements: CodeBlockItemListSyntax, exportedOnly: Bool) -> Set<String> {
    var names = Set<String>()
    for item in statements {
        if let declaration = item.item.as(ImportDeclSyntax.self) {
            if !exportedOnly || hasAttribute(named: "_exported", in: declaration.attributes),
               let name = declaration.path.first?.name.text {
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
            return declaration.path.first?.name.text == module ? nil : item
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
