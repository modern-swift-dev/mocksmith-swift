import MocksmithGeneration
import SwiftSyntax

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
    /// What makes two types equal.
    private enum Evidence {
        /// A requirement of a `where` clause.
        case requirement
        /// One property or alias must satisfy both declarations.
        case declaration
        /// The results of two functions, which could be overloads instead.
        case result
    }

    private struct Declared {
        let owner: DeclarationID
        let ancestors: Set<DeclarationID>
        let requirement: NarrowableRequirement
    }

    /// What stands for each associated type, by plain name, while it has no
    /// binding. Names can contain any character, so they are numbered.
    private let placeholders: [String: CanonicalType]
    /// Bound types by the placeholder they replace.
    private var bindings: [String: CanonicalType] = [:]
    /// Requirements for the bindings that no `where` clause states.
    private(set) var inferredRequirements: [String] = []

    init(names: Set<String>) {
        placeholders = Dictionary(uniqueKeysWithValues: names.sorted().enumerated().map { ($1, CanonicalType(head: "Self.#\($0)")) })
    }

    var isEmpty: Bool {
        placeholders.isEmpty
    }

    /// Whether a member states what an associated type is.
    func isBinding(_ member: DeclSyntax) -> Bool {
        member.as(TypeAliasDeclSyntax.self).map { $0.genericParameterClause == nil && placeholders[plainName($0.name.text)] != nil } ?? false
    }

    /// Canonical types in which an associated type is the type it is bound to.
    func applied(to types: CanonicalTypes) -> CanonicalTypes {
        var types = types
        types.associatedTypes = placeholders.mapValues(substituted)
        return types
    }

    /// Binds what the protocols determine, where one binding can decide others.
    ///
    /// The merged protocol that results goes through `SameTypeSolver.solve`, which decides the mock's
    /// generic parameters.
    mutating func bind(_ protocols: [ContributingProtocol]) -> PropertyConflict? {
        guard !isEmpty else {
            return nil
        }
        let stated = protocols.flatMap(sameTypeRequirements)
        let aliases = protocols.flatMap(aliasBindings)
        let declarations = declarations(in: protocols)
        let properties = restatedProperties(declarations)
        var count: Int
        repeat {
            count = bindings.count
            for (left, right) in stated {
                _ = unify(left, right, from: .requirement)
            }
            for (left, right) in aliases + properties.map({ ($0.type, $1.type) }) {
                _ = unify(left, right, from: .declaration)
            }
            if bindings.count == count {
                bindResults(declarations)
            }
        } while bindings.count != count
        for (inherited, redeclared) in properties {
            if let name = doubtfulNames(inherited.type, redeclared.type).min() {
                return PropertyConflict(inherited: inherited, redeclared: redeclared, associatedType: name)
            }
        }
        return nil
    }

    private func sameTypeRequirements(of contributing: ContributingProtocol) -> [(CanonicalType, CanonicalType)] {
        let types = applied(to: contributing.types)
        let members = contributing.declaration.memberBlock.members
        let clauses = members.compactMap { $0.decl.as(AssociatedTypeDeclSyntax.self)?.genericWhereClause }
            + (contributing.declaration.genericWhereClause.map { [$0] } ?? [])
        return clauses.flatMap(\.requirements).compactMap { requirement in
            guard let sameType = requirement.requirement.as(SameTypeRequirementSyntax.self),
                  let left = sameType.leftType.as(TypeSyntax.self), let right = sameType.rightType.as(TypeSyntax.self) else {
                return nil
            }
            return (types.type(left), types.type(right))
        }
    }

    private func aliasBindings(of contributing: ContributingProtocol) -> [(CanonicalType, CanonicalType)] {
        let types = applied(to: contributing.types)
        return contributing.declaration.memberBlock.members.compactMap { member in
            guard isBinding(member.decl), let alias = member.decl.as(TypeAliasDeclSyntax.self),
                  let placeholder = placeholders[plainName(alias.name.text)] else {
                return nil
            }
            return (placeholder, types.type(alias.initializer.value))
        }
    }

    /// The requirements by name, in the order of the protocols.
    private func declarations(in protocols: [ContributingProtocol]) -> [[Declared]] {
        var names: [String] = []
        var declarations: [String: [Declared]] = [:]
        for contributing in protocols {
            let types = applied(to: contributing.types)
            for member in contributing.declaration.memberBlock.members {
                guard let requirement = NarrowableRequirement(member.decl, types: types) else {
                    continue
                }
                if declarations[requirement.name] == nil {
                    names.append(requirement.name)
                }
                declarations[requirement.name, default: []]
                    .append(Declared(owner: contributing.record.id, ancestors: contributing.ancestors, requirement: requirement))
            }
        }
        return names.compactMap { declarations[$0] }
    }

    /// One property of the mock satisfies every declaration with its name.
    private func restatedProperties(_ declarations: [[Declared]]) -> [(NarrowableRequirement, NarrowableRequirement)] {
        declarations.flatMap { declarations -> [(NarrowableRequirement, NarrowableRequirement)] in
            let properties = declarations.map(\.requirement).filter(\.isProperty)
            return properties.indices.flatMap { index in
                properties[..<index].filter { key(of: $0) == key(of: properties[index]) }.map { ($0, properties[index]) }
            }
        }
    }

    /// A function with another result is an overload, unless it can only restate
    /// one inherited function with a concrete type.
    private mutating func bindResults(_ declarations: [[Declared]]) {
        for declarations in declarations where declarations.count > 1 {
            for inherited in declarations where !inherited.requirement.isProperty && !unboundNames(in: inherited.requirement.type).isEmpty {
                let key = key(of: inherited.requirement)
                let same = declarations.filter { self.key(of: $0.requirement) == key }
                let restated = same.filter { $0.owner != inherited.owner && $0.ancestors.contains(inherited.owner) }.map(\.requirement.type)
                guard same.count(where: { $0.owner == inherited.owner }) == 1, let type = restated.first,
                      restated.allSatisfy({ substituted($0) == substituted(type) }) else {
                    continue
                }
                var attempt = self
                if attempt.unify(inherited.requirement.type, type, from: .result) {
                    self = attempt
                }
            }
        }
    }

    /// What two declarations share unless they differ in more than their type.
    private func key(of requirement: NarrowableRequirement) -> String {
        memberKey(requirement.declaration, types: applied(to: requirement.types))
    }

    private func substituted(_ type: CanonicalType) -> CanonicalType {
        if let binding = bindings[type.head] {
            var bound = substituted(binding)
            bound.syntax = type.syntax ?? bound.syntax
            return bound
        }
        var type = type
        type.arguments = type.arguments.map(substituted)
        return type
    }

    /// The associated types without a binding that a type depends on.
    private func unboundNames(in type: CanonicalType) -> Set<String> {
        let type = substituted(type)
        let name = placeholders.first { $0.value == type }?.key
        return type.arguments.reduce(into: Set(name.map { [$0] } ?? [])) { $0.formUnion(unboundNames(in: $1)) }
    }

    /// Makes two types equal by binding associated types, as far as that is possible.
    /// - Returns: Whether the types are equal.
    private mutating func unify(_ left: CanonicalType, _ right: CanonicalType, from evidence: Evidence) -> Bool {
        let (left, right) = (substituted(left), substituted(right))
        guard left != right else {
            return true
        }
        for (dependent, other) in [(left, right), (right, left)] {
            guard let name = placeholders.first(where: { $0.value == dependent })?.key else {
                continue
            }
            let unbound = unboundNames(in: other)
            guard !unbound.contains(name), evidence != .result || unbound.isEmpty && !other.dependsOnRequirement else {
                return false
            }
            if evidence != .requirement {
                guard let type = other.syntax else {
                    return false
                }
                inferredRequirements.append("\(escapedIdentifier(name)) == \(type.trimmedDescription)")
            }
            bindings[dependent.head] = other
            return true
        }
        guard let pairs = left.correspondingArguments(right) else {
            return false
        }
        var isEqual = true
        for (left, right) in pairs {
            isEqual = unify(left, right, from: evidence) && isEqual
        }
        return isEqual
    }

    /// The associated types that decide whether two types are equal. Other
    /// differences may only be in the names that the generator cannot look up.
    private func doubtfulNames(_ left: CanonicalType, _ right: CanonicalType) -> Set<String> {
        let (left, right) = (substituted(left), substituted(right))
        guard left != right else {
            return []
        }
        if let pairs = left.correspondingArguments(right) {
            return pairs.reduce(into: []) { $0.formUnion(doubtfulNames($1.0, $1.1)) }
        }
        let (leftNames, rightNames) = (unboundNames(in: left), unboundNames(in: right))
        return leftNames == rightNames ? [] : leftNames.union(rightNames)
    }
}

/// A requirement whose type a redeclaration may narrow.
struct NarrowableRequirement {
    let name: String
    /// The declaration, for functions and subscripts without their result.
    let declaration: DeclSyntax
    let types: CanonicalTypes
    let type: CanonicalType
    /// The type as declared.
    let text: String

    var isProperty: Bool {
        declaration.is(VariableDeclSyntax.self)
    }

    init?(_ declaration: DeclSyntax, types: CanonicalTypes) {
        self.types = types
        let void = TypeSyntax(TupleTypeSyntax(elements: []))
        let declaredType: TypeSyntax
        if let property = declaration.as(VariableDeclSyntax.self), let binding = property.bindings.first,
           let pattern = binding.pattern.as(IdentifierPatternSyntax.self), let annotation = binding.typeAnnotation {
            name = plainName(pattern.identifier.text)
            declaredType = annotation.type
            type = types.type(declaredType)
            self.declaration = declaration
        } else if var function = declaration.as(FunctionDeclSyntax.self) {
            name = plainName(function.name.text)
            declaredType = function.signature.returnClause?.type ?? void
            type = types.inside(function.genericParameterClause).type(declaredType)
            function.signature.returnClause = nil
            self.declaration = DeclSyntax(function)
        } else if var subscripting = declaration.as(SubscriptDeclSyntax.self) {
            name = "subscript"
            declaredType = subscripting.returnClause.type
            type = types.inside(subscripting.genericParameterClause).type(declaredType)
            subscripting.returnClause.type = void
            self.declaration = DeclSyntax(subscripting)
        } else {
            return nil
        }
        text = declaredType.trimmedDescription
    }
}
