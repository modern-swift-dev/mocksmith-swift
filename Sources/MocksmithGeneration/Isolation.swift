import SwiftSyntax

/// Whether an attribute names a global actor. Global actors have type names and
/// take no arguments; the generator cannot see where the attribute is declared.
package func isGlobalActor(_ attribute: AttributeSyntax) -> Bool {
    let name = simpleName(attribute.attributeName.trimmedDescription)
    return attribute.arguments == nil && name.first?.isUppercase == true
        && !["Mockable", "MockNoncopyable"].contains(name) && !name.hasSuffix("Builder")
}

/// An attribute inside `#if` could name one too.
package func hasGlobalActor(_ attributes: AttributeListSyntax) -> Bool {
    attributes.contains { $0.as(AttributeSyntax.self).map(isGlobalActor) ?? true }
}

package func hasGlobalActor(_ declaration: DeclSyntax) -> Bool {
    declaration.asProtocol(WithAttributesSyntax.self).map { hasGlobalActor($0.attributes) } ?? false
}

package func isNonisolated(_ modifiers: DeclModifierListSyntax) -> Bool {
    modifiers.contains { $0.name.tokenKind == .keyword(.nonisolated) }
}

package func hasIsolatedParameter(_ declaration: DeclSyntax) -> Bool {
    declaredParameters(of: declaration).contains { hasSpecifier(.isolated, in: $0.type) }
}

/// Makes the witness of an async requirement without isolation run on its caller's actor.
/// The mock then records direct calls in order and passes on arguments that aren't `Sendable`,
/// whatever the isolation defaults of the module are. `@concurrent` asks for the opposite.
func runningOnCallersActor(_ declaration: DeclSyntax, inNonisolatedMock isNonisolatedMock: Bool) -> DeclSyntax {
    func isolated(_ declaration: some DeclSyntaxProtocol & WithAttributesSyntax & WithModifiersSyntax) -> DeclSyntax {
        let existing = declaration.modifiers.firstIndex { $0.name.tokenKind == .keyword(.nonisolated) }
        guard isAsync(DeclSyntax(declaration)), !hasAttribute(named: "concurrent", in: declaration.attributes),
              existing != nil || isNonisolatedMock && !hasGlobalActor(declaration.attributes) && !hasIsolatedParameter(DeclSyntax(declaration)) else {
            return DeclSyntax(declaration)
        }
        var declaration = declaration
        let modifier = DeclModifierSyntax(
            name: .keyword(.nonisolated),
            detail: DeclModifierDetailSyntax(detail: .identifier("nonsending")),
            trailingTrivia: .space
        )
        if let existing {
            declaration.modifiers[existing] = modifier
        } else {
            declaration.modifiers.append(modifier)
        }
        return DeclSyntax(declaration)
    }
    if let function = declaration.as(FunctionDeclSyntax.self) {
        return isolated(function)
    }
    if let variable = declaration.as(VariableDeclSyntax.self) {
        return isolated(variable)
    }
    if let subscriptDecl = declaration.as(SubscriptDeclSyntax.self) {
        return isolated(subscriptDecl)
    }
    if let initializer = declaration.as(InitializerDeclSyntax.self) {
        return isolated(initializer)
    }
    return declaration
}

private func isAsync(_ declaration: DeclSyntax) -> Bool {
    if let function = declaration.as(FunctionDeclSyntax.self) {
        return function.signature.effectSpecifiers?.asyncSpecifier != nil
    }
    if let initializer = declaration.as(InitializerDeclSyntax.self) {
        return initializer.signature.effectSpecifiers?.asyncSpecifier != nil
    }
    let accessorBlock = declaration.as(VariableDeclSyntax.self)?.bindings.first?.accessorBlock
        ?? declaration.as(SubscriptDeclSyntax.self)?.accessorBlock
    guard case let .accessors(accessors) = accessorBlock?.accessors else {
        return false
    }
    return accessors.contains { $0.effectSpecifiers?.asyncSpecifier != nil }
}
