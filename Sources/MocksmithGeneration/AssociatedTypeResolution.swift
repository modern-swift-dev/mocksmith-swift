import SwiftSyntax

/// Decides which associated types of a protocol become generic parameters of its
/// mock. A type fixed by a same-type requirement does not, and equal types share
/// one parameter, because Swift rejects such requirements on a class.
struct AssociatedTypeResolution {
    /// What each associated type is called inside the mock, by plain name.
    let replacements: [String: String]
    /// The type aliases that give the mock its associated types, in declaration order.
    let definitions: [(name: String, type: String)]
    /// The mock's generic parameters with their inherited types.
    let genericParameters: [String]
    /// The requirements that remain for the mock's generic parameters.
    let genericRequirements: [String]

    init(
        associatedTypes: [AssociatedTypeDeclSyntax],
        aliases: [TypeAliasDeclSyntax],
        requirements: [GenericRequirementSyntax],
        mockType: String
    ) {
        var seenNames = Set<String>()
        let associatedTypeNames = associatedTypes.map(\.name.text).filter { seenNames.insert(plainName($0)).inserted }
        let names = associatedTypeNames.map(plainName)
        var solver = SameTypeSolver(names: names, aliases: aliases)
        solver.solve(requirements.compactMap { $0.requirement.as(SameTypeRequirementSyntax.self) })

        var texts: [String: String] = [:]
        for name in names {
            texts[name] = solver.text(of: name, mockType: mockType)
        }
        replacements = texts
        definitions = associatedTypeNames.map { ($0, solver.text(of: plainName($0), mockType: mockType)) }
        for alias in aliases {
            texts[plainName(alias.name.text)] = solver.text(of: plainName(alias.name.text), mockType: mockType)
        }

        genericParameters = names.filter(solver.isGenericParameter).map { name in
            let inherited = associatedTypes.filter { solver.representative(of: plainName($0.name.text)) == name }
                .flatMap { $0.inheritanceClause?.inheritedTypes.map(\.type) ?? [] }
                .map { rewriteType($0, replacements: texts, mockType: mockType) }
            var seenTypes = Set<String>()
            let constraints = inherited.filter { seenTypes.insert($0).inserted }
            return genericParameterName(name) + (constraints.isEmpty ? "" : ": " + constraints.joined(separator: " & "))
        }
        genericRequirements = requirements.filter { solver.constrainsGenericParameter($0.requirement) }.map {
            rewriteType($0.requirement, replacements: texts, mockType: mockType)
        }
    }
}

/// The mock's generic parameter that stands for an associated type. The prefix keeps it
/// from hiding a type or another generic parameter.
private func genericParameterName(_ associatedType: String) -> String {
    escapedIdentifier("_Mock_" + associatedType)
}

/// The second declaration of an associated type, which Swift rejects.
package func duplicatedAssociatedType(in protocolDecl: ProtocolDeclSyntax) -> AssociatedTypeDeclSyntax? {
    var names = Set<String>()
    return protocolDecl.memberBlock.members.compactMap { $0.decl.as(AssociatedTypeDeclSyntax.self) }
        .first { !names.insert(plainName($0.name.text)).inserted }
}

package func duplicatedAssociatedTypeMessage(_ declaration: AssociatedTypeDeclSyntax) -> String {
    "associated type '\(plainName(declaration.name.text))' is declared more than once"
}

/// Works with plain names, since either spelling refers to the same type.
private struct SameTypeSolver {
    private let names: [String]
    private let aliases: [String: TypeSyntax]
    /// The earlier associated type that each equal one is replaced with.
    private var equal: [String: String] = [:]
    private var fixed: [String: TypeSyntax] = [:]
    /// What the members of generic parameters, such as `A.Element`, are equal to.
    private var equalPaths: [String: TypeSyntax] = [:]

    init(names: [String], aliases: [TypeAliasDeclSyntax]) {
        self.names = names
        self.aliases = aliases.filter { $0.genericParameterClause == nil }.reduce(into: [:]) { result, alias in
            result[plainName(alias.name.text)] = alias.initializer.value
        }
    }

    /// Fixing one type can turn a requirement on it into one that fixes another,
    /// so requirements are applied until none has an effect.
    ///
    /// This sees one protocol, as the macro does. `AssociatedTypeBindings.bind` in the generator runs
    /// before it and also compares the declarations of inherited protocols.
    mutating func solve(_ requirements: [SameTypeRequirementSyntax]) {
        let sides = requirements.compactMap { requirement -> (TypeSyntax, TypeSyntax)? in
            guard let left = requirement.leftType.as(TypeSyntax.self), let right = requirement.rightType.as(TypeSyntax.self) else {
                return nil
            }
            return (left, right)
        }
        while sides.contains(where: { apply($0, $1) }) {}
    }

    private mutating func apply(_ left: TypeSyntax, _ right: TypeSyntax) -> Bool {
        let (left, right) = (resolved(left), resolved(right))
        switch (genericParameter(left), genericParameter(right)) {
            case let (leftName?, rightName?):
                guard leftName != rightName, let first = names.first(where: { $0 == leftName || $0 == rightName }) else {
                    return false
                }
                equal[first == leftName ? rightName : leftName] = first
            case (_, nil) where isDependent(right):
                let path = pathKey(right)
                guard !isDependent(left) || pathKey(left) != path else {
                    return false
                }
                equalPaths[path] = left
            case (nil, _) where isDependent(left):
                equalPaths[pathKey(left)] = right
            // A type that depends on itself, such as `Item` in `[Item].Element == Item`, stays open.
            case let (name?, nil) where !mentions(name, in: right):
                fixed[name] = right
            case let (nil, name?) where !mentions(name, in: left):
                fixed[name] = left
            default:
                return false
        }
        return true
    }

    /// What a type is known to be equal to. A path such as `A.Element` stays a
    /// requirement, which a class can state, but may give `A.Element` a type.
    private func resolved(_ type: TypeSyntax) -> TypeSyntax {
        var type = expanded(type)
        var visited = Set<String>()
        while genericParameter(type) == nil, isDependent(type), visited.insert(pathKey(type)).inserted,
              let known = equalPaths[pathKey(type)] {
            type = expanded(known)
        }
        return type
    }

    /// Whether a type depends on an associated type, also through one that is already fixed.
    private func mentions(_ name: String, in type: TypeSyntax) -> Bool {
        var pending = [type]
        var visited = Set<String>()
        while let type = pending.popLast() {
            let types = Dictionary(uniqueKeysWithValues: Set(names).union(aliases.keys).map { ($0, escapedIdentifier($0)) })
            // Without `Self.`, every member is an unqualified name.
            let unqualified = TypeSyntax("\(raw: rewriteType(type, replacements: types, mockType: "Self"))")
            for mentioned in mentionedTypeNames(in: unqualified).map(representative) where visited.insert(mentioned).inserted {
                guard mentioned != name else {
                    return true
                }
                if let known = fixed[mentioned] ?? (names.contains(mentioned) ? nil : aliases[mentioned]) {
                    pending.append(known)
                }
            }
        }
        return false
    }

    private func isDependent(_ type: TypeSyntax) -> Bool {
        root(of: type).map { isGenericParameter(representative(of: $0)) } ?? false
    }

    /// The same text for every spelling of a dependent type.
    private func pathKey(_ type: TypeSyntax) -> String {
        rewriteType(type, replacements: Dictionary(uniqueKeysWithValues: names.map { ($0, escapedIdentifier(representative(of: $0))) }), mockType: "Self")
    }

    func representative(of name: String) -> String {
        var name = name
        while let earlier = equal[name] {
            name = earlier
        }
        return name
    }

    /// Whether the mock declares a generic parameter for this associated type.
    func isGenericParameter(_ name: String) -> Bool {
        names.contains(name) && equal[name] == nil && fixed[name] == nil
    }

    func constrainsGenericParameter(_ requirement: GenericRequirementSyntax.Requirement) -> Bool {
        switch requirement {
            case let .conformanceRequirement(conformance):
                return isDependent(expanded(conformance.leftType))
            case let .sameTypeRequirement(sameType):
                guard let left = sameType.leftType.as(TypeSyntax.self), let right = sameType.rightType.as(TypeSyntax.self) else {
                    return true
                }
                let areEqual = genericParameter(expanded(left)).map { $0 == genericParameter(expanded(right)) } ?? false
                return !areEqual && (isDependent(expanded(left)) || isDependent(expanded(right)))
            case .layoutRequirement:
                return true
        }
    }

    /// The spelling of an associated type or alias outside the protocol.
    func text(of name: String, mockType: String, without visited: Set<String> = []) -> String {
        let name = representative(of: name)
        guard !visited.contains(name), let type = fixed[name] ?? aliases[name] else {
            return names.contains(name) ? genericParameterName(name) : escapedIdentifier(name)
        }
        var replacements: [String: String] = [:]
        for token in type.tokens(viewMode: .sourceAccurate) {
            let mentioned = plainName(token.text)
            if names.contains(mentioned) || aliases[mentioned] != nil {
                replacements[mentioned] = text(of: mentioned, mockType: mockType, without: visited.union([name]))
            }
        }
        let text = rewriteType(type, replacements: replacements, mockType: mockType)
        let isCompound = type.is(FunctionTypeSyntax.self) || type.is(SomeOrAnyTypeSyntax.self)
            || type.is(CompositionTypeSyntax.self) || type.is(AttributedTypeSyntax.self)
        return isCompound ? "(\(text))" : text
    }

    /// Follows aliases that stand for a whole type.
    private func expanded(_ type: TypeSyntax) -> TypeSyntax {
        var type = type
        var visited = Set<String>()
        while let name = memberName(type), !names.contains(name), let alias = aliases[name], visited.insert(name).inserted {
            type = alias
        }
        return type
    }

    /// The generic parameter that a type is, unless it is fixed.
    private func genericParameter(_ type: TypeSyntax) -> String? {
        memberName(type).map(representative).flatMap { isGenericParameter($0) ? $0 : nil }
    }

    /// `A` for the types `A` and `Self.A`.
    private func memberName(_ type: TypeSyntax) -> String? {
        if let identifier = type.as(IdentifierTypeSyntax.self), identifier.genericArgumentClause == nil, identifier.moduleSelector == nil {
            return plainName(identifier.name.text)
        }
        guard let member = type.as(MemberTypeSyntax.self), member.genericArgumentClause == nil,
              member.baseType.as(IdentifierTypeSyntax.self)?.name.tokenKind == .keyword(.Self) else {
            return nil
        }
        return plainName(member.name.text)
    }

    /// The associated type that a dependent type such as `A.Element` starts from.
    private func root(of type: TypeSyntax) -> String? {
        if let name = memberName(type) {
            return names.contains(name) ? name : nil
        }
        return type.as(MemberTypeSyntax.self).flatMap { root(of: $0.baseType) }
    }
}
