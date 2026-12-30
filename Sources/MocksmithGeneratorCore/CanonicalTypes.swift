import MocksmithGeneration
import SwiftSyntax

/// A type without the choices that its spelling leaves, so that two types that
/// Swift considers the same are equal.
struct CanonicalType: Equatable, CustomStringConvertible {
    /// What the type is apart from its arguments, such as `Array` for `[Int]`.
    let head: String
    var arguments: [CanonicalType] = []
    /// The type as the requirement writes it, unless it is written only in an alias.
    var syntax: TypeSyntax?

    var description: String {
        arguments.isEmpty ? head : "\(head)<\(arguments.map(\.description).joined(separator: ","))>"
    }

    /// Whether the type only has a meaning inside one requirement or protocol.
    var dependsOnRequirement: Bool {
        head == "Self" || head.hasPrefix("$") || arguments.contains(where: \.dependsOnRequirement)
    }

    /// The arguments that must be equal for two types to be equal.
    func correspondingArguments(_ other: Self) -> [(Self, Self)]? {
        // Members of different types can be equal, and a composition has no order.
        guard head == other.head, arguments.count == other.arguments.count, !head.hasPrefix("."), head != "&", !arguments.isEmpty else {
            return nil
        }
        return Array(zip(arguments, other.arguments))
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.head == rhs.head && lhs.arguments == rhs.arguments
    }

    static let void = Self(head: "()")
    /// The error of a function type that has no `throws`.
    static let never = Self(head: "Never")
    static let anyError = Self(head: "Error")
}

/// A type alias whose declaration the generator can read.
struct AliasDefinition {
    let parameters: [String]
    let value: TypeSyntax
    /// What names mean where the alias is declared.
    let types: CanonicalTypes
    /// The associated types that an alias in a protocol can depend on.
    let associatedTypes: Set<String>
}

/// Spells types the same way whenever Swift considers them the same, so that
/// restated requirements are recognized.
struct CanonicalTypes {
    /// The generic parameters in scope, by declared name.
    var genericTypes: [String: CanonicalType] = [:]
    /// What names refer to, by the name as written, for names that do not mean
    /// the same everywhere.
    var declarations: [String: String] = [:]
    /// The aliases that names refer to, by the name as written.
    var aliases: [String: AliasDefinition] = [:]
    /// What the associated types of the protocol stand for.
    var associatedTypes: [String: CanonicalType] = [:]
    private var isInsideAlias = false

    func type(_ type: TypeSyntax) -> CanonicalType {
        var result = resolved(type)
        if !isInsideAlias {
            result.syntax = type
        }
        return result
    }

    private func resolved(_ type: TypeSyntax) -> CanonicalType {
        switch type.as(TypeSyntaxEnum.self) {
            case let .identifierType(identifier):
                let name = plainName(identifier.name.text)
                if let module = identifier.moduleSelector?.moduleName {
                    return named("\(plainName(module.text))::\(name)", name, identifier.genericArgumentClause)
                }
                return genericTypes[name] ?? named(name, name, identifier.genericArgumentClause)
            case let .memberType(member):
                let name = plainName(member.name.text)
                if let base = member.baseType.as(IdentifierTypeSyntax.self), base.genericArgumentClause == nil {
                    if base.name.tokenKind == .keyword(.Self) {
                        return named(name, name, member.genericArgumentClause)
                    }
                    let path = "\(plainName(base.name.text)).\(name)"
                    if base.name.text == "Swift" || aliases[path] != nil || declarations[path] != nil {
                        return named(path, name, member.genericArgumentClause)
                    }
                }
                return .init(head: ".\(name)", arguments: [self.type(member.baseType)] + arguments(member.genericArgumentClause))
            case let .optionalType(optional):
                return .init(head: "Optional", arguments: [self.type(optional.wrappedType)])
            case let .implicitlyUnwrappedOptionalType(optional):
                return .init(head: "Optional", arguments: [self.type(optional.wrappedType)])
            case let .arrayType(array):
                return .init(head: "Array", arguments: [self.type(array.element)])
            case let .dictionaryType(dictionary):
                return .init(head: "Dictionary", arguments: [self.type(dictionary.key), self.type(dictionary.value)])
            case let .tupleType(tuple):
                if tuple.elements.count == 1, let element = tuple.elements.first, element.ellipsis == nil {
                    return self.type(element.type)
                }
                let labels = tuple.elements.map { ($0.firstName.map { plainName($0.text) } ?? "") + ":" }
                return .init(head: "(\(labels.joined()))", arguments: tuple.elements.map { self.type($0.type) })
            case let .functionType(function):
                return self.type(function)
            case let .attributedType(attributed):
                return self.type(attributed, base: self.type(attributed.baseType))
            case let .someOrAnyType(constrained):
                let constraint = self.type(constrained.constraint)
                return constrained.someOrAnySpecifier.tokenKind == .keyword(.any) ? constraint : .init(head: "some", arguments: [constraint])
            case let .compositionType(composition):
                let elements = composition.elements.flatMap { conformedTypes($0.type) }
                return .init(head: "&", arguments: elements.sorted { $0.description < $1.description })
            case let .metatypeType(metatype):
                return .init(head: "metatype " + metatype.metatypeSpecifier.text, arguments: [self.type(metatype.baseType)])
            case let .packExpansionType(expansion):
                return .init(head: "repeat", arguments: [self.type(expansion.repetitionPattern)])
            case let .packElementType(element):
                return .init(head: "each", arguments: [self.type(element.pack)])
            default:
                return .init(head: tokens(type))
        }
    }

    /// What a function with this clause throws.
    func error(_ clause: ThrowsClauseSyntax?) -> CanonicalType {
        guard let clause else {
            return .never
        }
        return clause.type.map(type) ?? .anyError
    }

    /// A type with attributes or specifiers, whose underlying type is `base`.
    private func type(_ attributed: AttributedTypeSyntax, base: CanonicalType) -> CanonicalType {
        let attributes = attributed.attributes.map { element in
            // A global actor can be written with its module.
            guard let attribute = element.as(AttributeSyntax.self), attribute.arguments == nil else {
                return tokens(element)
            }
            return "@\(type(attribute.attributeName))"
        }
        return .init(head: ([tokens(attributed.specifiers)] + attributes.sorted()).joined(separator: " "), arguments: [base])
    }

    private func type(_ function: FunctionTypeSyntax) -> CanonicalType {
        let effects = function.effectSpecifiers
        let variadics = function.parameters.map { $0.ellipsis == nil ? "_" : "..." }
        return .init(
            head: "(\(variadics.joined()))\(effects?.asyncSpecifier == nil ? "" : "async")->",
            arguments: function.parameters.map { type($0.type) } + [error(effects?.throwsClause), type(function.returnClause.type)]
        )
    }

    /// The type that a name stands for, looked up as it is written in `path`.
    private func named(_ path: String, _ name: String, _ clause: GenericArgumentClauseSyntax?) -> CanonicalType {
        let arguments = arguments(clause)
        if let associatedType = associatedTypes[path] {
            return associatedType
        }
        if let alias = aliases[path], alias.parameters.count == arguments.count {
            var types = alias.types
            types.isInsideAlias = true
            types.associatedTypes = associatedTypes.filter { alias.associatedTypes.contains($0.key) }
            types.genericTypes = Dictionary(zip(alias.parameters, arguments)) { first, _ in first }
            return types.type(alias.value)
        }
        let declaration = declarations[path] ?? name
        return declaration == "Void" ? .void : .init(head: declaration, arguments: arguments)
    }

    private func arguments(_ clause: GenericArgumentClauseSyntax?) -> [CanonicalType] {
        clause?.arguments.map { argument in
            argument.argument.as(TypeSyntax.self).map(type) ?? .init(head: tokens(argument.argument))
        } ?? []
    }

    private func tokens(_ node: some SyntaxProtocol) -> String {
        node.tokens(viewMode: .sourceAccurate).map(\.text).joined(separator: " ")
    }

    /// The protocols that a constraint names, also through an alias of a composition.
    private func conformedTypes(_ constraint: TypeSyntax) -> [CanonicalType] {
        let type = type(constraint)
        return type.head == "&" ? type.arguments : [type]
    }

    /// The conformances that `constraint` requires of `subject`. Every type is an `Any`.
    private func conformances(of subject: CanonicalType, to constraint: TypeSyntax) -> [String] {
        conformedTypes(constraint).filter { $0.head != "Any" }.map { "\(subject):\($0)" }
    }

    private func requirement(_ requirement: GenericRequirementSyntax.Requirement) -> [String] {
        switch requirement {
            case let .conformanceRequirement(conformance):
                return conformances(of: type(conformance.leftType), to: conformance.rightType)
            case let .sameTypeRequirement(sameType):
                let left = sameType.leftType.as(TypeSyntax.self).map { type($0).description } ?? tokens(sameType.leftType)
                let right = sameType.rightType.as(TypeSyntax.self).map { type($0).description } ?? tokens(sameType.rightType)
                return [[left, right].sorted().joined(separator: "==")]
            case let .layoutRequirement(layout):
                return [tokens(layout)]
        }
    }

    /// The types inside a declaration, where its generic parameters are named by position.
    func inside(_ generics: GenericParameterClauseSyntax?) -> Self {
        var types = self
        for (position, parameter) in (generics?.parameters ?? []).enumerated() {
            types.genericTypes[plainName(parameter.name.text)] = Self.genericParameter(position)
        }
        return types
    }

    private static func genericParameter(_ position: Int) -> CanonicalType {
        .init(head: "$\(position)")
    }

    /// Identifies a signature. An opaque parameter is the generic parameter it stands for.
    func signatureKey(
        generics: GenericParameterClauseSyntax?,
        parameters: FunctionParameterListSyntax,
        result: TypeSyntax?,
        requirements: GenericWhereClauseSyntax?,
        label: (FunctionParameterSyntax) -> TokenSyntax
    ) -> String {
        let types = inside(generics)
        let genericParameters = Array(generics?.parameters ?? [])
        var specifiers = genericParameters.map { $0.specifier?.text ?? "" }
        var constraints = Set<String>()
        for (position, parameter) in genericParameters.enumerated() {
            if let inherited = parameter.inheritedType {
                constraints.formUnion(types.conformances(of: Self.genericParameter(position), to: inherited))
            }
        }
        for requirement in requirements?.requirements ?? [] {
            constraints.formUnion(types.requirement(requirement.requirement))
        }
        let parameterKeys = parameters.map { parameter in
            var type = types.type(parameter.type)
            let attributed = parameter.type.as(AttributedTypeSyntax.self)
            if let opaque = (attributed?.baseType ?? parameter.type).as(SomeOrAnyTypeSyntax.self),
               opaque.someOrAnySpecifier.tokenKind == .keyword(.some) {
                let generic = Self.genericParameter(specifiers.count)
                specifiers.append("")
                constraints.formUnion(types.conformances(of: generic, to: opaque.constraint))
                type = attributed.map { types.type($0, base: generic) } ?? generic
            }
            return "\(plainName(label(parameter).text)):\(type)\(parameter.ellipsis?.text ?? "")"
        }
        return "<\(specifiers.joined(separator: ","))>(\(parameterKeys.joined(separator: ",")))"
            + "->\(result.map(types.type) ?? .void) where \(constraints.sorted().joined(separator: ","))"
    }
}
