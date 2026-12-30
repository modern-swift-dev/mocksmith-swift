import MocksmithGeneration
import SwiftSyntax

/// A type as written in one protocol, with what its names mean there.
struct ScopedType {
    let type: TypeSyntax
    let types: CanonicalTypes
}

/// A protocol that a mock conforms to, as the generated file must spell it.
struct ContributingProtocol {
    let record: ProtocolRecord
    let declaration: ProtocolDeclSyntax
    let types: CanonicalTypes
    /// The protocol itself and those it inherits.
    let ancestors: Set<DeclarationID>
}

/// A property whose declarations cannot be shown to have the same type.
struct PropertyConflict {
    let inherited: NarrowableRequirement
    let redeclared: NarrowableRequirement
    let associatedType: String
}

/// The types that a protocol and the protocols it inherits give to their
/// associated types, by requirements, type aliases, and redeclarations.
struct AssociatedTypeBindings {
    /// The plain name of each associated type with the text that stands for it while
    /// it has no binding. Names can contain any character, so they are numbered.
    private let placeholders: [String: String]
    private var bindings: [String: ScopedType] = [:]
    /// Requirements for the bindings that no `where` clause states.
    private(set) var inferredRequirements: [String] = []

    init(names: Set<String>) {
        placeholders = Dictionary(uniqueKeysWithValues: names.sorted().enumerated().map { ($1, "Self.#\($0)") })
    }

    var isEmpty: Bool {
        placeholders.isEmpty
    }

    /// Whether a member states what an associated type is.
    func isBinding(_ member: DeclSyntax) -> Bool {
        member.as(TypeAliasDeclSyntax.self).map { $0.genericParameterClause == nil && placeholders[plainName($0.name.text)] != nil } ?? false
    }

    /// Binds what the protocols determine, where one binding can decide others.
    mutating func bind(_ protocols: [ContributingProtocol]) -> PropertyConflict? {
        guard !isEmpty else {
            return nil
        }
        let stated = protocols.flatMap(sameTypeRequirements)
        let aliases = protocols.flatMap(aliasBindings)
        let redeclarations = redeclarations(in: protocols)
        var isIncomplete = true
        while isIncomplete {
            isIncomplete = stated.contains { unify($0, $1, isStated: true) }
                || aliases.contains { unify($0, $1, isStated: false) }
                || redeclarations.contains { isRestated($0, $1) && unify($0.type, $1.type, isStated: false) }
        }
        for (inherited, redeclared) in redeclarations where inherited.isProperty && text(inherited.type) != text(redeclared.type) {
            if isRestated(inherited, redeclared),
               let name = unboundNames(in: inherited.type).union(unboundNames(in: redeclared.type)).min() {
                return PropertyConflict(inherited: inherited, redeclared: redeclared, associatedType: name)
            }
        }
        return nil
    }

    private func sameTypeRequirements(of contributing: ContributingProtocol) -> [(ScopedType, ScopedType)] {
        let members = contributing.declaration.memberBlock.members
        let clauses = members.compactMap { $0.decl.as(AssociatedTypeDeclSyntax.self)?.genericWhereClause }
            + (contributing.declaration.genericWhereClause.map { [$0] } ?? [])
        return clauses.flatMap(\.requirements).compactMap { requirement in
            guard let sameType = requirement.requirement.as(SameTypeRequirementSyntax.self),
                  let left = sameType.leftType.as(TypeSyntax.self), let right = sameType.rightType.as(TypeSyntax.self) else {
                return nil
            }
            return (ScopedType(type: left, types: contributing.types), ScopedType(type: right, types: contributing.types))
        }
    }

    private func aliasBindings(of contributing: ContributingProtocol) -> [(ScopedType, ScopedType)] {
        contributing.declaration.memberBlock.members.compactMap { member in
            guard isBinding(member.decl), let alias = member.decl.as(TypeAliasDeclSyntax.self) else {
                return nil
            }
            let name = TypeSyntax(IdentifierTypeSyntax(name: alias.name.trimmed))
            return (ScopedType(type: name, types: contributing.types), ScopedType(type: alias.initializer.value, types: contributing.types))
        }
    }

    /// The type of a property decides that of every property with its name. A
    /// function with another result is an overload, unless it is redeclared.
    private func redeclarations(in protocols: [ContributingProtocol]) -> [(NarrowableRequirement, NarrowableRequirement)] {
        var previous: [String: [(owner: DeclarationID, requirement: NarrowableRequirement)]] = [:]
        var result: [(NarrowableRequirement, NarrowableRequirement)] = []
        for contributing in protocols {
            let requirements = contributing.declaration.memberBlock.members.compactMap {
                NarrowableRequirement($0.decl, types: contributing.types)
            }
            for requirement in requirements {
                for inherited in previous[requirement.name] ?? [] where requirement.isProperty
                    || contributing.ancestors.contains(inherited.owner) {
                    result.append((inherited.requirement, requirement))
                }
            }
            for requirement in requirements {
                previous[requirement.name, default: []].append((contributing.record.id, requirement))
            }
        }
        return result
    }

    /// Whether two declarations differ at most in their type.
    private func isRestated(_ inherited: NarrowableRequirement, _ redeclared: NarrowableRequirement) -> Bool {
        memberKey(inherited.declaration, types: applied(to: inherited.type.types))
            == memberKey(redeclared.declaration, types: applied(to: redeclared.type.types))
    }

    /// Canonical types in which an associated type is the type it is bound to.
    func applied(to types: CanonicalTypes) -> CanonicalTypes {
        applied(to: types, without: [])
    }

    private func applied(to types: CanonicalTypes, without visited: Set<String>) -> CanonicalTypes {
        var result = types
        for (name, placeholder) in placeholders {
            if !visited.contains(name), let binding = bindings[name] {
                result.declarations[name] = applied(to: binding.types, without: visited.union([name])).text(binding.type)
            } else {
                result.declarations[name] = placeholder
            }
        }
        return result
    }

    private func text(_ scoped: ScopedType) -> String {
        applied(to: scoped.types).text(scoped.type)
    }

    /// The associated types without a binding that a type depends on.
    private func unboundNames(in scoped: ScopedType) -> Set<String> {
        let components = Set(text(scoped).split { !$0.isNumber && !$0.isLetter && $0 != "#" })
        return Set(placeholders.filter { components.contains($0.value.dropFirst("Self.".count)) }.keys)
    }

    /// Makes two types equal by binding an associated type, if that is possible.
    /// - Returns: Whether this added a binding.
    private mutating func unify(_ left: ScopedType, _ right: ScopedType, isStated: Bool) -> Bool {
        guard text(left) != text(right) else {
            return false
        }
        for (dependent, other) in [(left, right), (right, left)] {
            guard let name = placeholders.first(where: { $0.value == text(dependent) })?.key else {
                continue
            }
            guard !unboundNames(in: other).contains(name) else {
                return false
            }
            bindings[name] = other
            if !isStated {
                inferredRequirements.append("\(escapedIdentifier(name)) == \(other.type.trimmedDescription)")
            }
            return true
        }
        guard let leftElement = wrappedType(left.type), let rightElement = wrappedType(right.type),
              leftElement.isArray == rightElement.isArray else {
            return false
        }
        return unify(
            ScopedType(type: leftElement.type, types: left.types),
            ScopedType(type: rightElement.type, types: right.types),
            isStated: isStated
        )
    }

    private func wrappedType(_ type: TypeSyntax) -> (type: TypeSyntax, isArray: Bool)? {
        if let optional = type.as(OptionalTypeSyntax.self) {
            return (optional.wrappedType, false)
        }
        return type.as(ArrayTypeSyntax.self).map { ($0.element, true) }
    }
}

/// A requirement whose type a redeclaration may narrow.
struct NarrowableRequirement {
    let name: String
    /// The declaration, for functions and subscripts without their result.
    let declaration: DeclSyntax
    let type: ScopedType

    var isProperty: Bool {
        declaration.is(VariableDeclSyntax.self)
    }

    init?(_ declaration: DeclSyntax, types: CanonicalTypes) {
        let void = TypeSyntax(TupleTypeSyntax(elements: []))
        if let property = declaration.as(VariableDeclSyntax.self), let binding = property.bindings.first,
           let pattern = binding.pattern.as(IdentifierPatternSyntax.self), let type = binding.typeAnnotation?.type {
            name = plainName(pattern.identifier.text)
            self.declaration = declaration
            self.type = ScopedType(type: type, types: types)
        } else if var function = declaration.as(FunctionDeclSyntax.self) {
            name = plainName(function.name.text)
            type = ScopedType(type: function.signature.returnClause?.type ?? void, types: types)
            function.signature.returnClause = nil
            self.declaration = DeclSyntax(function)
        } else if var subscripting = declaration.as(SubscriptDeclSyntax.self) {
            name = "subscript"
            type = ScopedType(type: subscripting.returnClause.type, types: types)
            subscripting.returnClause.type = void
            self.declaration = DeclSyntax(subscripting)
        } else {
            return nil
        }
    }
}
