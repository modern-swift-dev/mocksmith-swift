import MocksmithGeneration
import SwiftSyntax

/// Spells types the same way whenever Swift considers them the same, so that
/// restated requirements are recognized.
struct CanonicalTypes {
    /// Canonical names of the generic parameters in scope, by declared name.
    var genericNames: [String: String] = [:]
    /// What names refer to, by the name as written, for names that do not mean
    /// the same everywhere.
    var declarations: [String: String] = [:]

    func text(_ type: TypeSyntax) -> String {
        switch type.as(TypeSyntaxEnum.self) {
            case let .identifierType(identifier):
                let name = plainName(identifier.name.text)
                if let genericName = genericNames[name] {
                    return genericName
                }
                return named(declarations[name] ?? name, identifier.genericArgumentClause)
            case let .memberType(member):
                if let base = member.baseType.as(IdentifierTypeSyntax.self), ["Self", "Swift"].contains(base.name.text) {
                    let name = plainName(member.name.text)
                    return named(base.name.text == "Self" ? declarations[name] ?? name : name, member.genericArgumentClause)
                }
                if let base = member.baseType.as(IdentifierTypeSyntax.self), base.genericArgumentClause == nil,
                   let declaration = declarations["\(plainName(base.name.text)).\(plainName(member.name.text))"] {
                    return named(declaration, member.genericArgumentClause)
                }
                return "\(text(member.baseType)).\(named(plainName(member.name.text), member.genericArgumentClause))"
            case let .optionalType(optional):
                return text(optional.wrappedType) + "?"
            case let .implicitlyUnwrappedOptionalType(optional):
                return text(optional.wrappedType) + "?"
            case let .arrayType(array):
                return "[\(text(array.element))]"
            case let .dictionaryType(dictionary):
                return "[\(text(dictionary.key)):\(text(dictionary.value))]"
            case let .tupleType(tuple):
                if tuple.elements.count == 1, let element = tuple.elements.first, element.ellipsis == nil {
                    return text(element.type)
                }
                return "(\(elements(tuple.elements, labeled: true)))"
            case let .functionType(function):
                let effects = tokens(function.effectSpecifiers)
                return "((\(elements(function.parameters, labeled: false)))\(effects)->\(text(function.returnClause.type)))"
            case let .attributedType(attributed):
                let attributes = attributed.attributes.map { tokens($0) }.sorted().joined()
                return "\(tokens(attributed.specifiers)) \(attributes) \(text(attributed.baseType))"
            case let .someOrAnyType(constrained):
                let constraint = text(constrained.constraint)
                return constrained.someOrAnySpecifier.tokenKind == .keyword(.any) ? constraint : "some \(constraint)"
            case let .compositionType(composition):
                return "(\(composition.elements.map { text($0.type) }.sorted().joined(separator: "&")))"
            case let .metatypeType(metatype):
                return "\(text(metatype.baseType)).\(metatype.metatypeSpecifier.text)"
            case let .packExpansionType(expansion):
                return "repeat \(text(expansion.repetitionPattern))"
            case let .packElementType(element):
                return "each \(text(element.pack))"
            default:
                return tokens(type)
        }
    }

    private func named(_ name: String, _ clause: GenericArgumentClauseSyntax?) -> String {
        let arguments = clause?.arguments.map { argument in
            argument.argument.as(TypeSyntax.self).map(text) ?? tokens(argument.argument)
        } ?? []
        switch (name, arguments.count) {
            case ("Void", 0): return "()"
            case ("Optional", 1): return "\(arguments[0])?"
            case ("Array", 1): return "[\(arguments[0])]"
            case ("Dictionary", 2): return "[\(arguments[0]):\(arguments[1])]"
            case (_, 0): return name
            default: return "\(name)<\(arguments.joined(separator: ","))>"
        }
    }

    private func elements(_ elements: TupleTypeElementListSyntax, labeled: Bool) -> String {
        elements.map { element in
            let label = labeled ? element.firstName.map { "\(plainName($0.text)):" } ?? "" : ""
            return "\(label)\(text(element.type))\(element.ellipsis?.text ?? "")"
        }.joined(separator: ",")
    }

    private func tokens(_ node: some SyntaxProtocol?) -> String {
        node?.tokens(viewMode: .sourceAccurate).map(\.text).joined(separator: " ") ?? ""
    }

    /// The conformances that `constraint` requires of `subject`.
    fileprivate func conformances(of subject: String, to constraint: TypeSyntax) -> [String] {
        let constraints = constraint.as(CompositionTypeSyntax.self)?.elements.map(\.type) ?? [constraint]
        return constraints.map { "\(subject):\(text($0))" }
    }

    fileprivate func requirement(_ requirement: GenericRequirementSyntax.Requirement) -> [String] {
        switch requirement {
            case let .conformanceRequirement(conformance):
                return conformances(of: text(conformance.leftType), to: conformance.rightType)
            case let .sameTypeRequirement(sameType):
                let left = sameType.leftType.as(TypeSyntax.self).map(text) ?? tokens(sameType.leftType)
                let right = sameType.rightType.as(TypeSyntax.self).map(text) ?? tokens(sameType.rightType)
                return [[left, right].sorted().joined(separator: "==")]
            case let .layoutRequirement(layout):
                return [tokens(layout)]
        }
    }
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
        let signature = signatureKey(
            generics: value.genericParameterClause,
            parameters: value.signature.parameterClause.parameters,
            result: value.signature.returnClause?.type,
            requirements: value.genericWhereClause,
            types: types
        ) { $0.firstName }
        return "function:\(staticPrefix(value.modifiers))\(plainName(value.name.text))\(signature)"
    }
    if let value = declaration.as(SubscriptDeclSyntax.self) {
        let signature = signatureKey(
            generics: value.genericParameterClause,
            parameters: value.parameterClause.parameters,
            result: value.returnClause.type,
            requirements: value.genericWhereClause,
            types: types
        ) { $0.secondName == nil ? .wildcardToken() : $0.firstName }
        return "subscript:\(staticPrefix(value.modifiers))\(signature)"
    }
    if let value = declaration.as(InitializerDeclSyntax.self) {
        let signature = signatureKey(
            generics: value.genericParameterClause,
            parameters: value.signature.parameterClause.parameters,
            result: nil,
            requirements: value.genericWhereClause,
            types: types
        ) { $0.firstName }
        return "initializer:\(signature)"
    }
    return "other:\(declaration.trimmedDescription)"
}

private func staticPrefix(_ modifiers: DeclModifierListSyntax) -> String {
    modifiers.contains { ["static", "class"].contains($0.name.text) } ? "static:" : ""
}

/// Generic parameters are named by position, and an opaque parameter is the
/// generic parameter it stands for.
private func signatureKey(
    generics: GenericParameterClauseSyntax?,
    parameters: FunctionParameterListSyntax,
    result: TypeSyntax?,
    requirements: GenericWhereClauseSyntax?,
    types: CanonicalTypes,
    label: (FunctionParameterSyntax) -> TokenSyntax
) -> String {
    var types = types
    let genericParameters = Array(generics?.parameters ?? [])
    for (position, parameter) in genericParameters.enumerated() {
        types.genericNames[plainName(parameter.name.text)] = "$\(position)"
    }
    var specifiers = genericParameters.map { $0.specifier?.text ?? "" }
    var constraints = Set<String>()
    for (position, parameter) in genericParameters.enumerated() {
        if let inherited = parameter.inheritedType {
            constraints.formUnion(types.conformances(of: "$\(position)", to: inherited))
        }
    }
    for requirement in requirements?.requirements ?? [] {
        constraints.formUnion(types.requirement(requirement.requirement))
    }
    let parameterKeys = parameters.map { parameter in
        var type = types.text(parameter.type)
        if let opaque = parameter.type.as(SomeOrAnyTypeSyntax.self), opaque.someOrAnySpecifier.tokenKind == .keyword(.some) {
            type = "$\(specifiers.count)"
            specifiers.append("")
            constraints.formUnion(types.conformances(of: type, to: opaque.constraint))
        }
        return "\(plainName(label(parameter).text)):\(type)\(parameter.ellipsis?.text ?? "")"
    }
    return "<\(specifiers.joined(separator: ","))>(\(parameterKeys.joined(separator: ",")))"
        + "->\(result.map(types.text) ?? "()") where \(constraints.sorted().joined(separator: ","))"
}

/// Whether a protocol may declare this requirement next to a synchronous one
/// with the same key, as an overload rather than as a restatement.
func isAsyncFunction(_ declaration: DeclSyntax) -> Bool {
    declaration.as(FunctionDeclSyntax.self)?.signature.effectSpecifiers?.asyncSpecifier != nil
}

/// Combines the declarations that several protocols make of one requirement, so
/// that its witness satisfies all of them: the constraints, setters, and
/// `@MockNoncopyable` marker of any, and only the effects that all of them have.
func mergeRequirements(
    _ inherited: MemberBlockItemSyntax,
    _ redeclared: MemberBlockItemSyntax
) -> MemberBlockItemSyntax {
    var result = redeclared
    if let previous = inherited.decl.as(AssociatedTypeDeclSyntax.self),
       let current = redeclared.decl.as(AssociatedTypeDeclSyntax.self) {
        result.decl = DeclSyntax(mergeAssociatedTypes(previous, current))
    } else if let previous = inherited.decl.as(VariableDeclSyntax.self),
              var current = redeclared.decl.as(VariableDeclSyntax.self),
              let previousBinding = previous.bindings.first,
              var currentBinding = current.bindings.first {
        currentBinding.accessorBlock = mergeAccessors(previousBinding.accessorBlock, currentBinding.accessorBlock)
        current.bindings = PatternBindingListSyntax([currentBinding])
        result.decl = DeclSyntax(keepingNoncopyableMarker(of: previous, on: current))
    } else if let previous = inherited.decl.as(SubscriptDeclSyntax.self),
              var current = redeclared.decl.as(SubscriptDeclSyntax.self) {
        current.accessorBlock = mergeAccessors(previous.accessorBlock, current.accessorBlock)
        result.decl = DeclSyntax(keepingNoncopyableMarker(of: previous, on: current))
    } else if let previous = inherited.decl.as(FunctionDeclSyntax.self),
              var current = redeclared.decl.as(FunctionDeclSyntax.self) {
        current.signature.effectSpecifiers = weakestEffects(previous.signature.effectSpecifiers, current.signature.effectSpecifiers)
        result.decl = DeclSyntax(keepingNoncopyableMarker(of: previous, on: current))
    } else if let previous = inherited.decl.as(InitializerDeclSyntax.self),
              var current = redeclared.decl.as(InitializerDeclSyntax.self) {
        if previous.optionalMark == nil {
            current.optionalMark = nil
        }
        current.signature.effectSpecifiers = weakestEffects(previous.signature.effectSpecifiers, current.signature.effectSpecifiers)
        result.decl = DeclSyntax(keepingNoncopyableMarker(of: previous, on: current))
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

private func keepingNoncopyableMarker<Declaration: WithAttributesSyntax>(
    of previous: Declaration,
    on current: Declaration
) -> Declaration {
    guard hasAttribute(named: "MockNoncopyable", in: previous.attributes),
          !hasAttribute(named: "MockNoncopyable", in: current.attributes) else {
        return current
    }
    let marker = AttributeSyntax(attributeName: IdentifierTypeSyntax(name: .identifier("MockNoncopyable")), trailingTrivia: .space)
    var current = current
    current.attributes.insert(.attribute(marker), at: current.attributes.startIndex)
    return current
}

/// A settable declaration has no getter effects, so its accessors satisfy both.
private func mergeAccessors(_ previous: AccessorBlockSyntax?, _ current: AccessorBlockSyntax?) -> AccessorBlockSyntax? {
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
    accessors[index].effectSpecifiers = weakestEffects(previousGetter.effectSpecifiers, accessors[index].effectSpecifiers)
    merged.accessors = .accessors(accessors)
    return merged
}

private func weakestEffects<Effects: EffectSpecifiersSyntax>(_ previous: Effects?, _ current: Effects?) -> Effects? {
    guard let previous, var merged = current else {
        return nil
    }
    if previous.asyncSpecifier == nil {
        merged.asyncSpecifier = nil
    }
    merged.throwsClause = weakestThrows(previous.throwsClause, merged.throwsClause)
    return merged.asyncSpecifier == nil && merged.throwsClause == nil ? nil : merged
}

/// The clause under which a witness may throw only what both clauses allow.
private func weakestThrows(_ previous: ThrowsClauseSyntax?, _ current: ThrowsClauseSyntax?) -> ThrowsClauseSyntax? {
    guard var previous, let current else {
        return nil
    }
    func isRethrows(_ clause: ThrowsClauseSyntax) -> Bool {
        clause.throwsSpecifier.tokenKind == .keyword(.rethrows)
    }
    func allowsAnyError(_ clause: ThrowsClauseSyntax) -> Bool {
        !isRethrows(clause) && clause.type.map { CanonicalTypes().text($0) == "Error" } ?? true
    }
    if allowsAnyError(previous) {
        return current
    }
    if allowsAnyError(current) {
        previous.trailingTrivia = current.trailingTrivia
        return previous
    }
    let isSameError = isRethrows(previous) == isRethrows(current)
        && previous.type.map(CanonicalTypes().text) == current.type.map(CanonicalTypes().text)
    return isSameError ? current : nil
}
