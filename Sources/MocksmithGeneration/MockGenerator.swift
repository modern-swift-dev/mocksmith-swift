import Foundation
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

private enum HelperConflict {
    case overloads
    case propertyAndMethod
}

/// Validates a protocol and renders its generated mock implementation.
package struct MockGenerator {
    let protocolDecl: ProtocolDeclSyntax
    let isActor: Bool

    /// Derived once per protocol; `render()` and the member models read these
    /// repeatedly while walking the member block.
    private let associatedTypes: AssociatedTypeResolution
    /// The requirements of every `where` clause, without those that state inheritance.
    private let genericRequirements: [GenericRequirementSyntax]
    private let replacements: [String: String]
    /// The types that the mock declares for its selectors, which hide other types inside it.
    /// Their names are associated types of the runtime's protocols.
    private let selectorTypes: Set<String>
    private let mockType: String
    private let conformanceType: String
    private let isObjectiveC: Bool
    private let configurationIsolation: String
    /// The access that the mock itself states.
    private let typeAccess: AccessLevel?
    /// The access of the mock's members.
    private let access: AccessLevel?
    /// The access of members that only the generated code uses.
    private let hiddenAccess: AccessLevel?
    /// Set for a `nonisolated` protocol, whose mock must not take the module's default isolation.
    private let isNonisolated: Bool

    package init(
        protocolDecl: ProtocolDeclSyntax,
        isActor: Bool,
        mockType: String? = nil,
        conformanceType: String? = nil,
        access: AccessLevel? = nil,
        lexicalContext: [Syntax] = []
    ) {
        self.protocolDecl = protocolDecl
        self.isActor = isActor

        let mockType = mockType ?? mockName(for: protocolDecl.name.text)
        self.mockType = mockType
        let members = protocolDecl.memberBlock.members
        let declarations = members.compactMap { $0.decl.as(AssociatedTypeDeclSyntax.self) }
        genericRequirements = declarations.flatMap { Array($0.genericWhereClause?.requirements ?? []) }
            + (protocolDecl.genericWhereClause?.requirements ?? []).filter { typeInheritedBySelf($0) == nil }
        associatedTypes = AssociatedTypeResolution(
            associatedTypes: declarations,
            aliases: members.compactMap { $0.decl.as(TypeAliasDeclSyntax.self) },
            requirements: genericRequirements,
            mockType: mockType
        )
        replacements = associatedTypes.replacements
        let hasStaticMembers = members.contains { item in
            item.decl.asProtocol(WithModifiersSyntax.self)?.modifiers.contains { ["static", "class"].contains($0.name.text) } == true
        }
        let selectors = ["Given", "Verify", "Calls", "MockState", "OrderExpect", "Perform"]
        selectorTypes = Set(selectors + (hasStaticMembers ? selectors.map { "Static" + $0 } : []))
        self.conformanceType = conformanceType ?? protocolDecl.name.text
        isObjectiveC = hasAttribute(named: "objc", in: protocolDecl.attributes)
            || inheritedTypes(of: protocolDecl).contains { $0.trimmedDescription.hasSuffix("NSObjectProtocol") }
        // A conforming class infers any global actor of the protocol, whatever its
        // attribute is named, so generated storage and DSL entry points always opt
        // out of isolation; the runtime protocols they witness are nonisolated.
        configurationIsolation = "nonisolated "
        let enclosingExtension = lexicalContext.first?.as(ExtensionDeclSyntax.self)
        typeAccess = access
        self.access = switch access {
            // A private protocol may use private types of its scope, which only members
            // without an explicit access level can mention.
            case .internal,
                 .private: nil
            // An extension gives its access to the types declared in it, but not to their members.
            case nil: enclosingExtension.flatMap { AccessLevel($0.modifiers) }.flatMap { [.public, .package].contains($0) ? $0 : nil }
            case .fileprivate,
                 .package,
                 .public: access
        }
        hiddenAccess = access == .private ? nil : .fileprivate
        isNonisolated = !isActor && protocolDecl.modifiers.contains { $0.name.tokenKind == .keyword(.nonisolated) }
    }

    /// What to call the associated types inside a requirement. One is left out when a generic
    /// parameter of the requirement hides it or a type in its replacement; the requirement then
    /// refers to it, if at all, by the mock's type alias.
    private func replacements(in clause: GenericParameterClauseSyntax?) -> [String: String] {
        guard let clause, !replacements.isEmpty else {
            return replacements
        }
        let hidden = Set(clause.parameters.map { plainName($0.name.text) })
        return replacements.filter { name, replacement in
            !hidden.contains(name) && mentionedTypeNames(in: TypeSyntax("\(raw: replacement)")).isDisjoint(with: hidden)
        }
    }

    private var members: [GeneratedMember] {
        var result: [GeneratedMember] = []
        for (index, item) in protocolDecl.memberBlock.members.enumerated() {
            let declaration = runningOnCallersActor(item.decl, inNonisolatedMock: isNonisolated)
            if let function = declaration.as(FunctionDeclSyntax.self) {
                var member = FunctionMember(
                    declaration: function,
                    index: index,
                    access: access,
                    replacements: replacements(in: function.genericParameterClause),
                    mockType: mockType,
                    factoryIsolation: configurationIsolation
                )
                member.overridesSuperclass = superclassMember(for: item.decl) == .overridden
                result.append(.function(member))
            } else if let variable = declaration.as(VariableDeclSyntax.self) {
                let superclassMember = superclassMember(for: item.decl)
                for var member in PropertyMember.make(variable, index: index, access: access, replacements: replacements, mockType: mockType, factoryIsolation: configurationIsolation) {
                    member.superclassMember = superclassMember
                    result.append(.property(member))
                }
            } else if let subscriptDecl = declaration.as(SubscriptDeclSyntax.self) {
                result
                    .append(
                        contentsOf: SubscriptMember.make(
                            subscriptDecl,
                            index: index,
                            access: access,
                            replacements: replacements(in: subscriptDecl.genericParameterClause),
                            mockType: mockType,
                            factoryIsolation: configurationIsolation
                        )
                        .map(GeneratedMember.subscriptMember)
                    )
            }
        }
        return result
    }

    /// The `NSObject` member that a requirement matches in an Objective-C mock.
    private func superclassMember(for declaration: DeclSyntax) -> NSObjectMember? {
        isObjectiveC
            ? NSObjectMember(declaration, inObjectiveCProtocol: hasAttribute(named: "objc", in: protocolDecl.attributes))
            : nil
    }

    private var initializerMembers: [InitializerMember] {
        protocolDecl.memberBlock.members.enumerated().compactMap { index, item in
            runningOnCallersActor(item.decl, inNonisolatedMock: isNonisolated).as(InitializerDeclSyntax.self).map {
                InitializerMember(
                    declaration: $0,
                    index: index,
                    access: access,
                    replacements: replacements(in: $0.genericParameterClause),
                    mockType: mockType,
                    factoryIsolation: configurationIsolation,
                    isActor: isActor,
                    isObjectiveC: isObjectiveC
                )
            }
        }
    }

    /// Finds requirements whose generated helpers would share a signature.
    /// Methods and subscripts with a result type of their own are disambiguated with
    /// a `returning:` metatype; any other conflict cannot be generated.
    private func helperConflicts(
        _ members: [GeneratedMember],
        _ initializers: [InitializerMember]
    ) -> (returnTypeOverloads: Set<String>, unresolved: [Int: HelperConflict]) {
        var returnTypeOverloads: Set<String> = []
        var unresolved: [Int: HelperConflict] = [:]
        var groups: [String: [GeneratedMember]] = [:]
        for member in members {
            for key in member.helperKeys {
                groups[key, default: []].append(member)
            }
        }
        for group in groups.values where group.count > 1 {
            guard group.allSatisfy({ $0.resultKey != nil }) else {
                group.forEach { unresolved[$0.index] = .propertyAndMethod }
                continue
            }
            for overloads in Dictionary(grouping: group, by: \.resultKey).values {
                if overloads.count == 1 {
                    returnTypeOverloads.formUnion(overloads.map(\.channelName))
                } else {
                    overloads.forEach { unresolved[$0.index] = .overloads }
                }
            }
        }
        for group in Dictionary(grouping: initializers, by: \.helperKey).values where group.count > 1 {
            group.forEach { unresolved[$0.index] = .overloads }
        }
        return (returnTypeOverloads, unresolved)
    }

    private func validateGenericRequirements(in context: some MacroExpansionContext) -> Bool {
        let inherited = protocolDecl.memberBlock.members.compactMap { $0.decl.as(AssociatedTypeDeclSyntax.self) }.flatMap { associatedType in
            // Filtering the syntax list itself would lose the locations of its elements.
            Array(associatedType.inheritanceClause?.inheritedTypes ?? []).filter { mentionsSelf($0.type) }.map {
                (text: "\(associatedType.name.text): \($0.type.trimmedDescription)", node: Syntax($0))
            }
        }
        let unsupported = inherited + genericRequirements.filter { mentionsSelf($0.requirement) }.map {
            (text: $0.requirement.trimmedDescription, node: Syntax($0))
        }
        for requirement in unsupported {
            diagnose(
                "'\(requirement.text)' is not supported: the mock cannot refer to itself in a generic requirement",
                at: requirement.node,
                in: context
            )
        }
        return unsupported.isEmpty
    }

    private func hiddenTypeMessage(_ name: String) -> String {
        "the mock declares a type named '\(name)', which hides the one that this requirement uses; "
            + "write it with its module or enclosing type, or use a type alias"
    }

    /// The mock's type aliases are the only place where a constraint can mention a hidden type.
    private func validateFixedTypes(in context: some MacroExpansionContext) -> Bool {
        for definition in associatedTypes.definitions {
            guard let name = unqualifiedType(named: selectorTypes, in: TypeSyntax("\(raw: definition.type)")) else {
                continue
            }
            let requirement = genericRequirements.first {
                $0.requirement.is(SameTypeRequirementSyntax.self) && unqualifiedType(named: [name], in: $0) != nil
            }
            diagnose(hiddenTypeMessage(name), at: requirement.map { Syntax($0.requirement) } ?? Syntax(protocolDecl), in: context)
            return false
        }
        return true
    }

    package func validate(in context: some MacroExpansionContext) -> Bool {
        var valid = validateGenericRequirements(in: context)
        valid = validateFixedTypes(in: context) && valid
        if let whereClause = protocolDecl.genericWhereClause, containsNoncopyableSuppression(whereClause) {
            diagnose("noncopyable associated-type constraints are not supported yet", at: protocolDecl, in: context)
            valid = false
        }
        if let whereClause = protocolDecl.genericWhereClause, containsSuppression(of: "Escapable", in: whereClause) {
            diagnose("non-escapable types are not supported", at: protocolDecl, in: context)
            valid = false
        }
        if let duplicate = duplicatedAssociatedType(in: protocolDecl) {
            diagnose(duplicatedAssociatedTypeMessage(duplicate), at: duplicate, in: context)
            valid = false
        }
        for item in protocolDecl.memberBlock.members {
            if containsSuppression(of: "Escapable", in: item.decl) {
                diagnose("non-escapable types are not supported", at: item.decl, in: context)
                valid = false
                continue
            }
            if let associatedType = item.decl.as(AssociatedTypeDeclSyntax.self) {
                if containsNoncopyableSuppression(associatedType) {
                    diagnose("noncopyable associated types are not supported yet", at: associatedType, in: context)
                    valid = false
                }
                let name = plainName(associatedType.name.text)
                if selectorTypes.contains(name) {
                    diagnose("associated type '\(name)' conflicts with a type that the mock declares; rename the associated type", at: associatedType, in: context)
                    valid = false
                }
                continue
            }
            // The mock inherits a protocol's type aliases through its conformance.
            if item.decl.is(TypeAliasDeclSyntax.self) {
                continue
            }
            if let message = unsupportedShapeMessage(for: item.decl) {
                diagnose(message, at: item.decl, in: context)
                valid = false
                continue
            }
            if let function = item.decl.as(FunctionDeclSyntax.self) {
                valid = validate(function, in: context) && valid
                continue
            }
            if let initializer = item.decl.as(InitializerDeclSyntax.self) {
                if initializer.signature.parameterClause.parameters.contains(where: { ["defaults", "configure"].contains($0.firstName.text) }) {
                    diagnoseWarning(
                        "configuration initializer omitted because defaults: and configure: are reserved labels",
                        at: initializer,
                        in: context
                    )
                }
                if initializer.signature.parameterClause.parameters.contains(where: { isNonescapingClosure($0) }) {
                    diagnose("nonescaping initializer closures cannot be recorded", at: initializer, in: context)
                    valid = false
                }
                continue
            }
            if let variable = item.decl.as(VariableDeclSyntax.self) {
                if PropertyMember.isSupported(variable) {
                    continue
                }
            }
            if let subscriptDecl = item.decl.as(SubscriptDeclSyntax.self), SubscriptMember.isSupported(subscriptDecl) {
                valid = validate(subscriptDecl, in: context) && valid
                continue
            }
            let message = item.decl.is(IfConfigDeclSyntax.self)
                ? "@Mockable does not support #if inside a protocol; wrap the whole protocol in #if instead"
                : "@Mockable supports associated types, methods, properties, subscripts, and initializers"
            diagnose(message, at: item.decl, in: context)
            valid = false
        }
        guard valid else {
            return false
        }
        let unresolved = helperConflicts(members, initializerMembers).unresolved
        for (index, item) in protocolDecl.memberBlock.members.enumerated() {
            if let conflict = unresolved[index] {
                diagnose(message(for: conflict, at: item.decl), at: item.decl, in: context)
            }
        }
        return unresolved.isEmpty
    }

    private func message(for conflict: HelperConflict, at declaration: DeclSyntax) -> String {
        guard case .overloads = conflict else {
            return "generated helpers for this requirement conflict with a property or method of the same name; rename one of them"
        }
        // Initializers have no result type to select an overload by.
        let isInitializer = declaration.is(InitializerDeclSyntax.self)
        if let attributed = declaration.asProtocol(WithAttributesSyntax.self), isTransientRequirement(attributed) {
            return "generated helpers for this noncopyable requirement conflict with another requirement; "
                + "they verify calls without recording arguments, so overloads must differ in argument labels"
                + (isInitializer ? "" : " or result type")
        }
        return "generated helpers for this requirement conflict with another requirement; overloads must differ in "
            + (isInitializer ? "parameter labels or recorded parameter types" : "parameter labels, recorded parameter types, or only in return type")
    }

    private static let transientPackMessage =
        "parameter packs are not supported on noncopyable requirements; remove @MockNoncopyable if every type is copyable"

    private func hasPack(_ clause: GenericParameterClauseSyntax?) -> Bool {
        clause?.parameters.contains { $0.specifier?.tokenKind == .keyword(.each) } == true
    }

    private func hasOpaqueParameter(_ clause: FunctionParameterClauseSyntax) -> Bool {
        clause.parameters.contains { opaqueParameterType($0.type, position: 0, replacements: [:], mockType: "") != nil }
    }

    /// Names a shape that no generated mock can implement, whatever the rest of the requirement looks like.
    private func unsupportedShapeMessage(for declaration: DeclSyntax) -> String? {
        if superclassMember(for: declaration) == .conflicting {
            return "this requirement conflicts with a member that the mock inherits from NSObject; rename the requirement"
        }
        if hasAttribute(named: "objc", in: protocolDecl.attributes), let initializer = declaration.as(InitializerDeclSyntax.self),
           initializer.signature.parameterClause.parameters.isEmpty, initializer.signature.effectSpecifiers?.throwsClause != nil {
            return "an '@objc' protocol cannot require a throwing 'init()' of an NSObject subclass; add a parameter to it"
        }
        let parameters = declaredParameters(of: declaration)
        if parameters.contains(where: { hasNestedOpaqueType($0.type) }) {
            return "opaque types nested inside a parameter type are not supported; use a generic parameter"
        }
        let genericParameters = declaration.asProtocol(WithGenericParametersSyntax.self)?.genericParameterClause?.parameters
        if genericParameters?.contains(where: { $0.specifier?.tokenKind == .keyword(.let) }) == true {
            return "integer generic parameters are not supported yet"
        }
        let packCount = genericParameters?.count(where: { $0.specifier?.tokenKind == .keyword(.each) }) ?? 0
        if packCount > 1 || (packCount == 1 && !supportsPack(declaration, parameters: parameters)) {
            return "parameter packs currently require one pack parameter"
        }
        let ownTypes = selectorTypes.subtracting(genericParameters?.map { plainName($0.name.text) } ?? [])
        if let name = unqualifiedType(named: ownTypes, in: declaration) {
            return hiddenTypeMessage(name)
        }
        if let function = declaration.as(FunctionDeclSyntax.self) {
            if case let name = plainName(function.name.text), selectorTypes.contains(name) {
                return reservedNameMessage(name, kind: "method")
            }
            switch function.name.tokenKind {
                case .binaryOperator,
                     .postfixOperator,
                     .prefixOperator:
                    return "operator requirements are not supported; require a named method and implement the operator in a protocol extension"
                default:
                    return nil
            }
        }
        let accessorBlock = declaration.as(SubscriptDeclSyntax.self)?.accessorBlock
            ?? declaration.as(VariableDeclSyntax.self)?.bindings.first?.accessorBlock
        if let accessor = unsupportedAccessor(accessorBlock) {
            return "'\(accessor)' accessors are not supported; a mock can only implement 'get' and 'set'"
        }
        if let pattern = declaration.as(VariableDeclSyntax.self)?.bindings.first?.pattern, case let name = plainName(pattern.trimmedDescription),
           selectorTypes.union(["given", "perform", "_genericMockRegistry"]).contains(name) || name.hasPrefix("_mocksmith") {
            return reservedNameMessage(name, kind: "property")
        }
        return nil
    }

    private func reservedNameMessage(_ name: String, kind: String) -> String {
        "a \(kind) named '\(name)' conflicts with a member of the generated mock; rename the \(kind)"
    }

    private func supportsPack(_ declaration: DeclSyntax, parameters: [FunctionParameterSyntax]) -> Bool {
        if let initializer = declaration.as(InitializerDeclSyntax.self), isTransientRequirement(initializer) {
            // Noncopyable initializers record no arguments.
            return true
        }
        guard parameters.count == 1, let type = parameters.first?.type else {
            return false
        }
        if type.trimmedDescription.hasPrefix("repeat each ") {
            return true
        }
        // An initializer has no answer or action, so it can also record a pack as one tuple.
        return declaration.is(InitializerDeclSyntax.self) && !type.is(PackExpansionTypeSyntax.self)
    }

    private func validate(_ function: FunctionDeclSyntax, in context: some MacroExpansionContext) -> Bool {
        let transient = isTransientRequirement(function)
        if transient, function.signature.parameterClause.parameters.contains(where: { isNonescapingClosure($0) }) {
            diagnose("nonescaping closure parameters are not supported on noncopyable requirements", at: function, in: context)
            return false
        }
        if transient, hasPack(function.genericParameterClause) {
            diagnose(Self.transientPackMessage, at: function, in: context)
            return false
        }
        if transient, function.signature.parameterClause.parameters.count > 1,
           function.signature.parameterClause.parameters.contains(where: { hasSpecifier(.borrowing, in: $0.type) }) {
            diagnose(
                "a noncopyable requirement cannot combine a borrowing parameter with other parameters; "
                    + "remove 'borrowing' if the parameter is copyable, or use a single wrapper parameter",
                at: function,
                in: context
            )
            return false
        }
        if transient, function.signature.parameterClause.parameters.count > 1,
           function.genericParameterClause != nil || hasOpaqueParameter(function.signature.parameterClause) {
            diagnose("generic multiargument noncopyable requirements are not supported yet; use a named wrapper parameter", at: function, in: context)
            return false
        }
        if function.signature.returnClause?.type.trimmedDescription.contains("some ") == true {
            diagnose("opaque result types are not valid protocol requirements", at: function, in: context)
            return false
        }
        return true
    }

    private func validate(_ subscriptDecl: SubscriptDeclSyntax, in context: some MacroExpansionContext) -> Bool {
        let settable = hasSetter(subscriptDecl.accessorBlock)
        let hasValuePack = hasPack(subscriptDecl.genericParameterClause)
        let transient = isTransientRequirement(subscriptDecl)
        let hasNonescapingClosure = subscriptDecl.parameterClause.parameters.contains(where: { isNonescapingClosure($0) })
        if transient, hasNonescapingClosure {
            diagnose("nonescaping closure parameters are not supported on noncopyable requirements", at: subscriptDecl, in: context)
            return false
        }
        if hasNonescapingClosure {
            diagnose("nonescaping subscript closures cannot be recorded", at: subscriptDecl, in: context)
            return false
        }
        if transient, hasValuePack {
            diagnose(Self.transientPackMessage, at: subscriptDecl, in: context)
            return false
        }
        if settable, hasValuePack {
            diagnose("settable parameter-pack subscripts are not supported yet", at: subscriptDecl, in: context)
            return false
        }
        let transientFieldCount = subscriptDecl.parameterClause.parameters.count + (settable ? 1 : 0)
        let isGeneric = subscriptDecl.genericParameterClause != nil || hasOpaqueParameter(subscriptDecl.parameterClause)
        if transient, isGeneric, transientFieldCount > 1 {
            diagnose("generic multiargument noncopyable subscripts cannot form a transient argument aggregate", at: subscriptDecl, in: context)
            return false
        }
        return true
    }

    package func render() -> String {
        let genericParts = associatedTypes.genericParameters
        let generics = genericParts.isEmpty ? "" : "<\(genericParts.joined(separator: ", "))>"
        let combinedWhere = associatedTypes.genericRequirements.joined(separator: ", ")
        let mockWhere = combinedWhere.isEmpty ? "" : " where " + combinedWhere
        let typealiases = associatedTypes.definitions.map { "    \(access.modifier)typealias \($0.name) = \($0.type)" }.joined(separator: "\n")
        let typealiasSection = typealiases.isEmpty ? "" : typealiases + "\n\n"
        let availability = protocolDecl.attributes.compactMap { element -> String? in
            guard let attribute = element.as(AttributeSyntax.self) else {
                return nil
            }
            let name = attribute.attributeName.trimmedDescription.split(separator: ".").last.map(String.init) ?? ""
            return name == "available" || name == "_spi" || (name.hasSuffix("Actor") && name != "Mockable") ? attribute.trimmedDescription : nil
        }.joined(separator: "\n")
        let attributePrefix = availability.isEmpty ? "" : availability + "\n"
        let kind = isActor ? "actor" : "class"
        let isolation = configurationIsolation
        let initializers = initializerMembers
        let built = members
        let returnTypeOverloads = helperConflicts(built, initializers).returnTypeOverloads
        let all = built.map { returnTypeOverloads.contains($0.channelName) ? $0.disambiguatingReturnType() : $0 }
        let instance = all.filter { !$0.isStatic }
        let staticMembers = all.filter(\.isStatic)
        let genericMembers = instance.filter(\.usesRegistry)
        let memberChannels = all.filter { !$0.usesRegistry }.map { member in
            if member.isStatic {
                return "    \(isolation)private static var \(member.channelName): \(member.channelType) {\n        Mocksmith::StaticMockRegistry.shared.member(owner: Self.self, key: \"\(member.channelName)\") { \(member.channelConstructor) }\n    }"
            }
            return "    \(isolation)private let \(member.channelName) = \(member.channelConstructor)"
        }
        let initializerChannels = initializers.filter { !$0.usesRegistry }.map { "    \(isolation)private let \($0.channelName) = \($0.channelType)(name: \"\($0.displayName)\")" }
        let argumentStructs = all.compactMap(\.argumentsStructDeclaration)
        let channels = (argumentStructs + memberChannels + initializerChannels).joined(separator: "\n")
        let initializerSignatures = Set(initializers.map(\.witnessCollisionKey))
        let initializerWitnesses = initializers.flatMap { initializer in
            let defaults = initializerSignatures.contains(initializer.defaultsCollisionKey) ? "" : initializer.defaultsWitness
            let configuration = initializerSignatures.contains(initializer.configurationCollisionKey) ? "" : initializer.configurationWitness
            return [initializer.witness, defaults, configuration]
        }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        let memberWitnesses = all.map(\.witness).filter { !$0.isEmpty }
        let witnesses = (memberWitnesses + (initializerWitnesses.isEmpty ? [] : [initializerWitnesses])).joined(separator: "\n\n")
        let givenFactories = instance.map(\.givenFactory).joined(separator: "\n\n")
        let verifyFactories = (instance.map(\.verifyFactory) + initializers.map(\.verifyFactory)).joined(separator: "\n\n")
        let callsFactories = (instance.map(\.callsFactory) + initializers.map(\.callsFactory)).filter { !$0.isEmpty }.joined(separator: "\n\n")
        let stateFactories = instance.map(\.stateFactory).filter { !$0.isEmpty }.joined(separator: "\n\n")
        let orderFactories = (instance.map(\.orderFactory) + initializers.map(\.orderFactory)).joined(separator: "\n\n")
        let performFactories = instance.map(\.performFactory).joined(separator: "\n\n")
        let staticGivenFactories = staticMembers.map(\.givenFactory).joined(separator: "\n\n")
        let staticVerifyFactories = staticMembers.map(\.verifyFactory).joined(separator: "\n\n")
        let staticCallsFactories = staticMembers.map(\.callsFactory).filter { !$0.isEmpty }.joined(separator: "\n\n")
        let staticStateFactories = staticMembers.map(\.stateFactory).filter { !$0.isEmpty }.joined(separator: "\n\n")
        let staticOrderFactories = staticMembers.map(\.orderFactory).joined(separator: "\n\n")
        let staticPerformFactories = staticMembers.map(\.performFactory).joined(separator: "\n\n")
        let resets = (instance.filter { !$0.usesRegistry }.map { "        \($0.channelName).reset(scopes)" } + initializers.filter { !$0.usesRegistry }
            .map { "        \($0.channelName).reset(scopes)" }).joined(separator: "\n")
        let channelSection = channels.isEmpty ? "" : channels + "\n\n"
        let givenSection = givenFactories.isEmpty ? "" : "\n\n" + givenFactories
        let verifySection = verifyFactories.isEmpty ? "" : "\n\n" + verifyFactories
        let orderSection = orderFactories.isEmpty ? "" : "\n\n" + orderFactories
        let performSection = performFactories.isEmpty ? "" : "\n\n" + performFactories
        let witnessSection = witnesses.isEmpty ? "" : "\n\n" + witnesses
        let resetSection = resets.isEmpty ? "" : "\n" + resets + "\n    "
        let needsGenericRegistry = !genericMembers.isEmpty || initializers.contains(where: \.usesRegistry)
        let genericRegistry = needsGenericRegistry ? "    \(isolation)private let _genericMockRegistry = Mocksmith::GenericMockRegistry()\n\n" : ""
        let orderedChannels = instance.filter { !$0.usesRegistry }.map { "\($0.channelName).orderedInvocations" }
            + initializers.filter { !$0.usesRegistry }.map { "\($0.channelName).orderedInvocations" }
            + (needsGenericRegistry ? ["_genericMockRegistry.orderedInvocations"] : [])
        let orderedExpression = invocationExpression(orderedChannels)
        let orderedInvocations = "    \(hiddenAccess.modifier)\(isolation)var _mocksmithOrderedInvocations: [_MocksmithInvocation] { \(orderedExpression) }\n\n"
        let unverifiedChannels = instance.filter { !$0.usesRegistry }.map { "\($0.channelName)._mocksmithUnverifiedInvocations" }
            + initializers.filter { !$0.usesRegistry }.map { "\($0.channelName)._mocksmithUnverifiedInvocations" }
            + (needsGenericRegistry ? ["_genericMockRegistry.unverifiedInvocations"] : [])
        let unverifiedExpression = invocationExpression(unverifiedChannels)
        let unverifiedInvocations = "    \(access.modifier)\(isolation)var _mocksmithUnverifiedInvocations: [_MocksmithInvocation] { \(unverifiedExpression) }\n\n"
        let staticConformance = staticMembers.isEmpty ? "" : ", Mocksmith::StaticMock, Mocksmith::InOrderStaticMock, _MocksmithExhaustiveStaticMock, _MocksmithStaticCallInspectable, _MocksmithStaticStateControllable"
        let defaultPolicy = "    \(isolation)private let _mocksmithDefaultPolicy: Mocksmith::MockDefaultPolicy\n\n"
        let defaultInitializer: String = if initializers.isEmpty {
            isObjectiveC
                ? "    \(access.modifier)override init() {\n        _mocksmithDefaultPolicy = .strict\n        super.init()\n    }\n\n    \(access.modifier)init(defaults: Mocksmith::MockDefaultPolicy) {\n        _mocksmithDefaultPolicy = defaults\n        super.init()\n    }\n\n    \(access.modifier)init(defaults: Mocksmith::MockDefaultPolicy = .strict, configure: (\(mockType)) -> Swift::Void) {\n        _mocksmithDefaultPolicy = defaults\n        super.init()\n        configure(self)\n    }\n\n"
                : "    \(access.modifier)init() { _mocksmithDefaultPolicy = .strict }\n\n    \(access.modifier)init(defaults: Mocksmith::MockDefaultPolicy) { _mocksmithDefaultPolicy = defaults }\n\n    \(access.modifier)init(defaults: Mocksmith::MockDefaultPolicy = .strict, configure: (\(mockType)) -> Swift::Void) {\n        _mocksmithDefaultPolicy = defaults\n        configure(self)\n    }\n\n"
        } else {
            ""
        }
        let staticDSL = staticMembers.isEmpty ? "" : """


            \(access.modifier)\(isolation)struct StaticGiven {
                \(hiddenAccess.modifier)let _mocksmithMock: \(mockType).Type

        \(staticGivenFactories)
            }

            \(access.modifier)\(isolation)struct StaticVerify {
                \(hiddenAccess.modifier)let _mocksmithMock: \(mockType).Type
                \(hiddenAccess.modifier)let _mocksmithCount: Mocksmith::Count
                \(hiddenAccess.modifier)let _mocksmithReport: (Mocksmith::VerificationResult) -> Swift::Void

        \(staticVerifyFactories)
            }

            \(access.modifier)\(isolation)struct StaticCalls {
                \(hiddenAccess.modifier)let _mocksmithMock: \(mockType).Type

        \(staticCallsFactories)
            }

            \(access.modifier)\(isolation)struct StaticMockState {
                \(hiddenAccess.modifier)let _mocksmithMock: \(mockType).Type

        \(staticStateFactories)
            }

            \(access.modifier)\(isolation)struct StaticOrderExpect {
                \(hiddenAccess.modifier)let _mocksmithMock: \(mockType).Type
                \(hiddenAccess.modifier)let _mocksmithOrder: Mocksmith::InOrder

        \(staticOrderFactories)
            }

            \(access.modifier)\(isolation)struct StaticPerform {
                \(hiddenAccess.modifier)let _mocksmithMock: \(mockType).Type

        \(staticPerformFactories)
            }

            \(access.modifier)\(isolation)static func given() -> StaticGiven { StaticGiven(_mocksmithMock: self) }
            \(access.modifier)\(isolation)static func _mocksmithStaticCalls() -> StaticCalls { StaticCalls(_mocksmithMock: self) }
            \(access.modifier)\(isolation)static func _mocksmithStaticState() -> StaticMockState { StaticMockState(_mocksmithMock: self) }
            \(access.modifier)\(isolation)static func perform() -> StaticPerform { StaticPerform(_mocksmithMock: self) }
            \(access.modifier)\(isolation)static func orderExpectations(in order: Mocksmith::InOrder) -> StaticOrderExpect {
                StaticOrderExpect(_mocksmithMock: self, _mocksmithOrder: order)
            }
            \(access.modifier)\(isolation)static var _mocksmithUnverifiedInvocations: [_MocksmithInvocation] {
                Mocksmith::StaticMockRegistry.shared.unverifiedInvocations(owner: Self.self)
            }
            \(access.modifier)\(isolation)static func verification(
                count: Mocksmith::Count,
                report: @escaping (Mocksmith::VerificationResult) -> Swift::Void
            ) -> StaticVerify {
                StaticVerify(_mocksmithMock: self, _mocksmithCount: count, _mocksmithReport: report)
            }
            \(access.modifier)\(isolation)static func resetMock(_ scopes: Mocksmith::MockScope...) {
                Mocksmith::StaticMockRegistry.shared.reset(owner: Self.self, scopes: scopes)
            }
        """

        let superclass = isObjectiveC ? "Foundation::NSObject, " : ""
        return attributePrefix + typeAccess.modifier + (isNonisolated ? "nonisolated " : "") + "final \(kind) \(mockType)\(generics): \(superclass)\(conformanceType), Mocksmith::Mock, Mocksmith::InOrderMock, _MocksmithExhaustiveMock, _MocksmithCallInspectable, _MocksmithStateControllable\(staticConformance)\(mockWhere) {\n"
            + typealiasSection
            + defaultPolicy
            + genericRegistry
            + orderedInvocations
            + unverifiedInvocations
            + channelSection
            + defaultInitializer
            + "    \(access.modifier)\(isolation)struct Given {\n"
            + "        \(hiddenAccess.modifier)let _mocksmithMock: \(mockType)\(givenSection)\n"
            + "    }\n\n"
            + "    \(access.modifier)\(isolation)struct Verify {\n"
            + "        \(hiddenAccess.modifier)let _mocksmithMock: \(mockType)\n"
            + "        \(hiddenAccess.modifier)let _mocksmithCount: Mocksmith::Count\n"
            + "        \(hiddenAccess.modifier)let _mocksmithReport: (Mocksmith::VerificationResult) -> Swift::Void\(verifySection)\n"
            + "    }\n\n"
            + "    \(access.modifier)\(isolation)struct Calls {\n"
            + "        \(hiddenAccess.modifier)let _mocksmithMock: \(mockType)\(callsFactories.isEmpty ? "" : "\n\n" + callsFactories)\n"
            + "    }\n\n"
            + "    \(access.modifier)\(isolation)struct MockState {\n"
            + "        \(hiddenAccess.modifier)let _mocksmithMock: \(mockType)\(stateFactories.isEmpty ? "" : "\n\n" + stateFactories)\n"
            + "    }\n\n"
            + "    \(access.modifier)\(isolation)struct OrderExpect {\n"
            + "        \(hiddenAccess.modifier)let _mocksmithMock: \(mockType)\n"
            + "        \(hiddenAccess.modifier)let _mocksmithOrder: Mocksmith::InOrder\(orderSection)\n"
            + "    }\n\n"
            + "    \(access.modifier)\(isolation)struct Perform {\n"
            + "        \(hiddenAccess.modifier)let _mocksmithMock: \(mockType)\(performSection)\n"
            + "    }\n\n"
            + "    \(access.modifier)\(isolation)func given() -> Given { Given(_mocksmithMock: self) }\n"
            + "    \(access.modifier)\(isolation)func _mocksmithCalls() -> Calls { Calls(_mocksmithMock: self) }\n"
            + "    \(access.modifier)\(isolation)func _mocksmithState() -> MockState { MockState(_mocksmithMock: self) }\n"
            + "    \(access.modifier)\(isolation)func perform() -> Perform { Perform(_mocksmithMock: self) }\n"
            + "    \(access.modifier)\(isolation)func orderExpectations(in order: Mocksmith::InOrder) -> OrderExpect {\n"
            + "        OrderExpect(_mocksmithMock: self, _mocksmithOrder: order)\n"
            + "    }\n"
            + "    \(access.modifier)\(isolation)func verification(\n"
            + "        count: Mocksmith::Count,\n"
            + "        report: @escaping (Mocksmith::VerificationResult) -> Swift::Void\n"
            + "    ) -> Verify { Verify(_mocksmithMock: self, _mocksmithCount: count, _mocksmithReport: report) }\n"
            + "    \(access.modifier)\(isolation)func resetMock(_ scopes: Mocksmith::MockScope...) {\(resetSection)\(needsGenericRegistry ? "\n        _genericMockRegistry.reset(scopes)" : "")\n    }"
            + staticDSL
            + witnessSection + "\n}"
    }

    private func invocationExpression(_ channels: [String]) -> String {
        switch channels.count {
            case 0: "[]"
            case 1: channels[0]
            // Avoid a growing chain of overloaded + expressions in the generated Swift.
            default: "[" + channels.joined(separator: ", ") + "].flatMap { $0 }"
        }
    }
}
