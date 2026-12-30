import MocksmithGeneration
import SwiftSyntax

/// A requirement as one protocol declares it, with what its names mean there.
struct ScopedRequirement {
    var member: MemberBlockItemSyntax
    let types: CanonicalTypes
}

/// Identifies the requirement a declaration states. Effects and failability are
/// left out: Swift lets one witness satisfy declarations that differ in them.
func memberKey(_ declaration: DeclSyntax, types: CanonicalTypes) -> String {
    if let value = declaration.as(AssociatedTypeDeclSyntax.self) {
        return "associatedtype:\(plainName(value.name.text))"
    }
    if let value = declaration.as(TypeAliasDeclSyntax.self) {
        return "typealias:\(plainName(value.name.text))"
    }
    if let value = declaration.as(VariableDeclSyntax.self),
       let name = value.bindings.first?.pattern.as(IdentifierPatternSyntax.self)?.identifier.text {
        return "property:\(staticPrefix(value.modifiers))\(plainName(name))"
    }
    if let value = declaration.as(FunctionDeclSyntax.self) {
        let signature = types.signatureKey(
            generics: value.genericParameterClause,
            parameters: value.signature.parameterClause.parameters,
            result: value.signature.returnClause?.type,
            requirements: value.genericWhereClause
        ) { $0.firstName }
        return "function:\(staticPrefix(value.modifiers))\(plainName(value.name.text))\(signature)"
    }
    if let value = declaration.as(SubscriptDeclSyntax.self) {
        let signature = types.signatureKey(
            generics: value.genericParameterClause,
            parameters: value.parameterClause.parameters,
            result: value.returnClause.type,
            requirements: value.genericWhereClause
        ) { $0.secondName == nil ? .wildcardToken() : $0.firstName }
        return "subscript:\(staticPrefix(value.modifiers))\(signature)"
    }
    if let value = declaration.as(InitializerDeclSyntax.self) {
        let signature = types.signatureKey(
            generics: value.genericParameterClause,
            parameters: value.signature.parameterClause.parameters,
            result: nil,
            requirements: value.genericWhereClause
        ) { $0.firstName }
        return "initializer:\(signature)"
    }
    return "other:\(declaration.trimmedDescription)"
}

private func staticPrefix(_ modifiers: DeclModifierListSyntax) -> String {
    modifiers.contains { ["static", "class"].contains($0.name.text) } ? "static:" : ""
}

/// Whether a protocol may declare this requirement next to a synchronous one
/// with the same key, as an overload rather than as a restatement.
func isAsyncFunction(_ declaration: DeclSyntax) -> Bool {
    declaration.as(FunctionDeclSyntax.self)?.signature.effectSpecifiers?.asyncSpecifier != nil
}

/// Combines the declarations that several protocols make of one requirement, so
/// that its witness satisfies all of them: the constraints, setters, and
/// `@MockNoncopyable` marker of any, and only the effects that all of them have.
func mergeRequirements(_ inherited: ScopedRequirement, _ redeclared: ScopedRequirement) -> ScopedRequirement {
    let previous = inherited.member.decl
    let current = redeclared.member.decl
    let error = weakestError(inherited, redeclared)
    // A typed error can only be written with the generic parameters of its declaration.
    var result = error == .inherited ? inherited : redeclared
    if let previous = previous.as(AssociatedTypeDeclSyntax.self), let current = current.as(AssociatedTypeDeclSyntax.self) {
        result.member.decl = DeclSyntax(mergeAssociatedTypes(previous, current))
    } else if let previous = previous.as(VariableDeclSyntax.self), let current = current.as(VariableDeclSyntax.self),
              var merged = result.member.decl.as(VariableDeclSyntax.self), var binding = merged.bindings.first {
        binding.accessorBlock = mergeAccessors(previous.bindings.first?.accessorBlock, current.bindings.first?.accessorBlock, error)
        merged.bindings = PatternBindingListSyntax([binding])
        result.member.decl = DeclSyntax(withMergedAttributes(previous, current, on: merged))
    } else if let previous = previous.as(SubscriptDeclSyntax.self), let current = current.as(SubscriptDeclSyntax.self),
              var merged = result.member.decl.as(SubscriptDeclSyntax.self) {
        merged.accessorBlock = mergeAccessors(previous.accessorBlock, current.accessorBlock, error)
        result.member.decl = DeclSyntax(withMergedAttributes(previous, current, on: merged))
    } else if let previous = previous.as(FunctionDeclSyntax.self), let current = current.as(FunctionDeclSyntax.self),
              var merged = result.member.decl.as(FunctionDeclSyntax.self) {
        merged.signature.effectSpecifiers = weakestEffects(previous.signature.effectSpecifiers, current.signature.effectSpecifiers, error)
        result.member.decl = DeclSyntax(withMergedAttributes(previous, current, on: merged))
    } else if let previous = previous.as(InitializerDeclSyntax.self), let current = current.as(InitializerDeclSyntax.self),
              var merged = result.member.decl.as(InitializerDeclSyntax.self) {
        merged.optionalMark = previous.optionalMark == nil ? nil : current.optionalMark
        merged.signature.effectSpecifiers = weakestEffects(previous.signature.effectSpecifiers, current.signature.effectSpecifiers, error)
        result.member.decl = DeclSyntax(withMergedAttributes(previous, current, on: merged))
    }
    return result
}

private func mergeAssociatedTypes(
    _ previous: AssociatedTypeDeclSyntax,
    _ redeclared: AssociatedTypeDeclSyntax
) -> AssociatedTypeDeclSyntax {
    var current = redeclared
    var seenTypes = Set<String>()
    var inheritedTypes = Array(previous.inheritanceClause?.inheritedTypes ?? [])
    inheritedTypes.append(contentsOf: current.inheritanceClause?.inheritedTypes ?? [])
    inheritedTypes = inheritedTypes.filter { seenTypes.insert($0.type.trimmedDescription).inserted }
    if var clause = current.inheritanceClause ?? previous.inheritanceClause {
        for index in inheritedTypes.indices {
            inheritedTypes[index].trailingComma = index < inheritedTypes.count - 1
                ? .commaToken(trailingTrivia: .space) : nil
        }
        clause.inheritedTypes = InheritedTypeListSyntax(inheritedTypes)
        current.inheritanceClause = clause
    }

    var seenRequirements = Set<String>()
    var requirements = Array(previous.genericWhereClause?.requirements ?? [])
    requirements.append(contentsOf: current.genericWhereClause?.requirements ?? [])
    requirements = requirements.filter { seenRequirements.insert($0.requirement.trimmedDescription).inserted }
    if var clause = current.genericWhereClause ?? previous.genericWhereClause {
        for index in requirements.indices {
            requirements[index].trailingComma = index < requirements.count - 1
                ? .commaToken(trailingTrivia: .space) : nil
        }
        clause.requirements = GenericRequirementListSyntax(requirements)
        current.genericWhereClause = clause
    }
    return current
}

/// Gives a merged declaration the attributes of the redeclaration, and the
/// `@MockNoncopyable` marker of either.
private func withMergedAttributes<Declaration: WithAttributesSyntax>(
    _ previous: Declaration,
    _ current: Declaration,
    on merged: Declaration
) -> Declaration {
    var merged = merged
    merged.attributes = current.attributes
    if hasAttribute(named: "MockNoncopyable", in: previous.attributes), !hasAttribute(named: "MockNoncopyable", in: current.attributes) {
        let marker = AttributeSyntax(attributeName: IdentifierTypeSyntax(name: .identifier("MockNoncopyable")), trailingTrivia: .space)
        merged.attributes.insert(.attribute(marker), at: merged.attributes.startIndex)
    }
    return merged
}

/// A settable declaration has no getter effects, so its accessors satisfy both.
private func mergeAccessors(_ previous: AccessorBlockSyntax?, _ current: AccessorBlockSyntax?, _ error: WeakestError) -> AccessorBlockSyntax? {
    guard let previous, var merged = current, !hasSetter(merged) else {
        return current
    }
    guard !hasSetter(previous) else {
        return previous
    }
    guard case let .accessors(previousAccessors) = previous.accessors, let previousGetter = previousAccessors.first,
          case var .accessors(accessors) = merged.accessors, let index = accessors.indices.first else {
        return merged
    }
    accessors[index].effectSpecifiers = weakestEffects(previousGetter.effectSpecifiers, accessors[index].effectSpecifiers, error)
    merged.accessors = .accessors(accessors)
    return merged
}

private func weakestEffects<Effects: EffectSpecifiersSyntax>(_ previous: Effects?, _ current: Effects?, _ error: WeakestError) -> Effects? {
    guard let previous, var merged = current else {
        return nil
    }
    if previous.asyncSpecifier == nil {
        merged.asyncSpecifier = nil
    }
    switch error {
        case .inherited:
            merged.throwsClause = previous.throwsClause?.with(\.trailingTrivia, merged.throwsClause?.trailingTrivia ?? .space)
        case .redeclared:
            break
        case .none:
            merged.throwsClause = nil
    }
    return merged.asyncSpecifier == nil && merged.throwsClause == nil ? nil : merged
}

/// The declaration whose `throws` clause allows only what both clauses allow.
private enum WeakestError {
    case inherited
    case redeclared
    case none
}

private func weakestError(_ inherited: ScopedRequirement, _ redeclared: ScopedRequirement) -> WeakestError {
    guard let previous = throwsClause(of: inherited.member.decl), let current = throwsClause(of: redeclared.member.decl) else {
        return .none
    }
    func isRethrows(_ clause: ThrowsClauseSyntax) -> Bool {
        clause.throwsSpecifier.tokenKind == .keyword(.rethrows)
    }
    let previousError = inherited.types.inside(genericParameters(of: inherited.member.decl)).error(previous)
    let currentError = redeclared.types.inside(genericParameters(of: redeclared.member.decl)).error(current)
    if !isRethrows(previous), previousError == .anyError {
        return .redeclared
    }
    if !isRethrows(current), currentError == .anyError {
        return .inherited
    }
    return isRethrows(previous) == isRethrows(current) && previousError == currentError ? .redeclared : .none
}

private func genericParameters(of declaration: DeclSyntax) -> GenericParameterClauseSyntax? {
    declaration.asProtocol(WithGenericParametersSyntax.self)?.genericParameterClause
}

/// The `throws` clause of a function, an initializer, or a getter.
private func throwsClause(of declaration: DeclSyntax) -> ThrowsClauseSyntax? {
    if let function = declaration.as(FunctionDeclSyntax.self) {
        return function.signature.effectSpecifiers?.throwsClause
    }
    if let initializer = declaration.as(InitializerDeclSyntax.self) {
        return initializer.signature.effectSpecifiers?.throwsClause
    }
    let accessorBlock = declaration.as(VariableDeclSyntax.self)?.bindings.first?.accessorBlock
        ?? declaration.as(SubscriptDeclSyntax.self)?.accessorBlock
    guard case let .accessors(accessors) = accessorBlock?.accessors else {
        return nil
    }
    return accessors.first?.effectSpecifiers?.throwsClause
}
