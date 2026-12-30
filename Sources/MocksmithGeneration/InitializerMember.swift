import Foundation
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// Models generated recording and verification for an initializer requirement.
///
/// Every value derived from the declaration is computed once in `init`; the
/// witnesses and factories below read them many times while rendering.
struct InitializerMember {
    let declaration: InitializerDeclSyntax
    let index: Int
    let access: String
    let replacements: [String: String]
    let mockType: String
    let factoryIsolation: String
    let isActor: Bool
    let isObjectiveC: Bool

    let parameters: [ParameterInfo]
    let witnessParameters: FunctionParameterClauseSyntax
    let opaqueParameters: [(name: String, constraint: String)]
    let isGeneric: Bool
    let isTransient: Bool
    let argumentsType: String
    let channelType: String
    let availability: String
    let usesRegistry: Bool
    let genericTypes: [String]
    let packGenericNames: [String]
    let genericClause: String
    let whereClause: String
    let channelName: String
    let displayName: String
    let matcherDeclarations: String
    let witnessCollisionKey: String
    let defaultsCollisionKey: String
    let configurationCollisionKey: String
    /// Type-pinning and label parameters for transient factories, which take no matchers.
    private let transientArguments: String

    init(
        declaration: InitializerDeclSyntax,
        index: Int,
        access: String,
        replacements: [String: String],
        mockType: String,
        factoryIsolation: String,
        isActor: Bool,
        isObjectiveC: Bool
    ) {
        self.declaration = declaration
        self.index = index
        self.access = access
        self.replacements = replacements
        self.mockType = mockType
        self.factoryIsolation = factoryIsolation
        self.isActor = isActor
        self.isObjectiveC = isObjectiveC

        let declaredParameters = Array(declaration.signature.parameterClause.parameters)
        var opaqueNamesByPosition: [Int: String] = [:]
        opaqueParameters = declaredParameters.enumerated().compactMap { position, parameter in
            let opaque = opaqueParameterType(parameter.type, position: position, replacements: replacements, mockType: mockType)
            opaqueNamesByPosition[position] = opaque?.name
            return opaque
        }
        let rewrittenTypes = declaredParameters.map { rewriteType($0.type, replacements: replacements, mockType: mockType) }
        let localNames = localParameterNames(of: declaredParameters, genericParameters: declaration.genericParameterClause, positionalPrefix: "argument")
        witnessParameters = witnessParameterClause(declaration.signature.parameterClause, localNames: localNames, opaqueNames: opaqueNamesByPosition)
        let parameters = declaredParameters.enumerated().map { position, parameter in
            ParameterInfo(
                declared: parameter,
                position: position,
                local: localNames[position],
                opaqueName: opaqueNamesByPosition[position],
                replacements: replacements,
                mockType: mockType
            )
        }
        self.parameters = parameters
        matcherDeclarations = parameters.map(\.declaration).joined(separator: ", ")
        channelName = "_mock_initializer_\(index)"
        displayName = memberDisplayName("init", labels: declaredParameters.map(\.firstName.text))

        isTransient = isTransientRequirement(declaration)
        if isTransient {
            argumentsType = "Swift::Void"
        } else if parameters.count == 1, parameters[0].isPack {
            argumentsType = "(\(parameters[0].type))"
        } else {
            argumentsType = switch parameters.count {
                case 0: "Swift::Void"
                case 1: parameters[0].type
                default: "(" + parameters.map { "\(argumentLabel($0.local)): \($0.type)" }.joined(separator: ", ") + ")"
            }
        }
        channelType = "Mocksmith::\(isTransient ? "TransientMockMember" : "MockMember")<\(argumentsType), Swift::Void, Swift::Void>"

        isGeneric = declaration.genericParameterClause != nil || !opaqueParameters.isEmpty
        availability = availabilityAttributes(declaration.attributes)
        usesRegistry = isGeneric || !availability.isEmpty

        let genericParameters = declaration.genericParameterClause?.parameters
        let generics = GenericParameters(declaration.genericParameterClause, opaque: opaqueParameters, replacements: replacements, mockType: mockType)
        genericTypes = generics.types
        packGenericNames = generics.packNames
        genericClause = generics.clause
        let rewrittenWhereClause = declaration.genericWhereClause.map { rewriteType($0, replacements: replacements, mockType: mockType) }
        whereClause = rewrittenWhereClause.map { " " + $0 } ?? ""

        let explicitTypeTokens = genericParameters?.map { parameter -> String in
            if parameter.specifier != nil {
                return "_ types: repeat (each \(parameter.name.text)).Type"
            }
            return "\(typeTokenLabel(for: parameter.name.text)) _: \(parameter.name.text).Type"
        } ?? []
        let opaqueTypeTokens = parameters.indices.compactMap { position in
            opaqueNamesByPosition[position].map { "\(escapedIdentifier(plainName(parameters[position].local) + "Type")) _: \($0).Type" }
        }
        transientArguments = (explicitTypeTokens + opaqueTypeTokens + countOnlyLabels(parameters)).joined(separator: ", ")

        // Collision keys canonicalize generic parameter names so that initializers
        // differing only in those names still collide.
        let genericNames = (genericParameters?.map(\.name.text) ?? []) + opaqueParameters.map(\.name)
        let canonicalize: (String) -> String = { canonicalizeGenerics(genericNames, in: $0) }
        let parameterKeys = declaredParameters.enumerated().map { position, parameter in
            "\(parameter.firstName.text):\(canonicalize(rewrittenTypes[position]))\(parameter.ellipsis?.text ?? "")"
        }
        let keyPrefix = canonicalize(declaration.genericParameterClause.map { rewriteType($0, replacements: replacements, mockType: mockType) } ?? "")
        let keySuffix = canonicalize(rewrittenWhereClause ?? "")
        let collisionKey: ([String]) -> String = { appending in
            keyPrefix + "(" + (parameterKeys + appending).joined(separator: ",") + ")" + keySuffix
        }
        witnessCollisionKey = collisionKey([])
        defaultsCollisionKey = collisionKey(["defaults:MockDefaultPolicy"])
        configurationCollisionKey = collisionKey(["defaults:MockDefaultPolicy", "configure:(\(mockType))->Void"])
    }

    /// Initializers with equal keys would declare identical helpers.
    var helperKey: String {
        let arguments = isTransient ? transientArguments : parameters.map { "\($0.external):\($0.type)" }.joined(separator: ",")
        let genericNames = (declaration.genericParameterClause?.parameters.map(\.name.text) ?? []) + opaqueParameters.map(\.name)
        return canonicalizeGenerics(genericNames, in: "initializer\(genericClause)(\(arguments))\(whereClause)")
    }

    var registrySetup: String {
        guard !packGenericNames.isEmpty else {
            return ""
        }
        var value = "var _mocksmithTypeIDs: [Swift::ObjectIdentifier] = \(objectIdentifierList(genericTypes))\n            "
        for name in packGenericNames {
            value += "for _mocksmithType in repeat (each \(name)).self { _mocksmithTypeIDs.append(Swift::ObjectIdentifier(_mocksmithType)) }\n            "
        }
        return value
    }

    var registryTypes: String {
        packGenericNames.isEmpty ? objectIdentifierList(genericTypes) : "_mocksmithTypeIDs"
    }

    var registryResolution: String {
        guard usesRegistry else {
            return ""
        }
        return "\(registrySetup)let _mocksmithMember: \(channelType) = _mocksmithMock._genericMockRegistry.member(key: \"\(channelName)\", typeIDs: \(registryTypes)) { \(channelType)(name: \"\(displayName)\") }\n            "
    }

    var witnessRegistryResolution: String {
        guard usesRegistry else {
            return ""
        }
        return "\(registrySetup.replacingOccurrences(of: "            ", with: "        "))let _mocksmithMember: \(channelType) = _genericMockRegistry.member(key: \"\(channelName)\", typeIDs: \(registryTypes)) { \(channelType)(name: \"\(displayName)\") }\n        "
    }

    var channelReference: String {
        usesRegistry ? "_mocksmithMember" : "_mocksmithMock.\(channelName)"
    }

    var argumentsExpression: String {
        if parameters.count == 1, parameters[0].isPack {
            return "(repeat each \(parameters[0].local))"
        }
        return switch parameters.count {
            case 0: "()"
            case 1: parameters[0].argument
            default: "(" + parameters.map(\.aggregateField).joined(separator: ", ") + ")"
        }
    }

    var matcherClosure: String {
        guard !parameters.isEmpty else {
            return "{ _ in true }"
        }
        if parameters.count == 1, let parameter = parameters.first, parameter.isPack {
            return "{ arguments in var result = true; for (argument, matcher) in repeat (each arguments, each \(parameter.matcher)) { result = result && matcher.matches(argument) }; return result }"
        }
        return "{ arguments in " + parameters.map { parameter in
            let value = parameters.count == 1 ? "arguments" : "arguments.\(parameter.local)"
            return "\(parameter.matcher).matches(\(value))"
        }.joined(separator: " && ") + " }"
    }

    private var superclassInitialization: String {
        isObjectiveC ? "super.init()\n        " : ""
    }

    /// Records the call, evaluating any `@autoclosure` argument. Its error is thrown
    /// when the initializer can throw it.
    private var recording: String {
        let channel = usesRegistry ? "_mocksmithMember" : channelName
        guard !isTransient else {
            return "\(channel).record()"
        }
        let evaluated = parameters.compactMap(\.autoclosureEffects)
        let throwing = evaluated.filter(\.isThrowing)
        let record = (throwing.isEmpty ? "" : "try ") + (evaluated.contains(where: \.isAsync) ? "await " : "")
            + "\(channel).record(\(argumentsExpression))"
        let effects = DeclaredEffects(declaration.signature.effectSpecifiers, replacements: replacements, mockType: mockType)
        if throwing.isEmpty || effects.isThrowing && throwing.allSatisfy({ effects.typedError == nil || $0.typedError == effects.typedError }) {
            return record
        }
        let rethrowing = effects.typedError.map { "\(typedErrorCatch($0))\n        " } ?? ""
        return "do { \(record) }\n        \(rethrowing)catch { Swift::preconditionFailure(\"\(displayName) cannot throw an autoclosure's error: \\(error)\") }"
    }

    var witness: String {
        let required = isActor ? "" : "required "
        // `NSObject.init()` has no effects and cannot fail, so an initializer that overrides it cannot either.
        let overridesSuperclass = isObjectiveC && parameters.isEmpty
        let override = overridesSuperclass ? "override " : ""
        let optionalMark = overridesSuperclass ? "" : declaration.optionalMark?.text ?? ""
        let signature = overridesSuperclass
            ? "()"
            : rewriteType(declaration.signature.with(\.parameterClause, witnessParameters), replacements: replacements, mockType: mockType)
        let attributes = declaration.attributes.map(\.trimmedDescription).joined(separator: "\n    ")
        let attributePrefix = attributes.isEmpty ? "" : "    " + attributes + "\n"
        let ignored = Set(["required", "public", "package", "internal", "fileprivate", "private"])
        let modifiers = declaration.modifiers.map(overridesSuperclass ? \.name.text : \.trimmedDescription).filter { !ignored.contains($0) }.joined(separator: " ")
        let modifierPrefix = modifiers.isEmpty ? "" : modifiers + " "
        return "\(attributePrefix)    \(access)\(required)\(override)\(modifierPrefix)init\(optionalMark)\(genericClause)\(signature)\(whereClause) {\n        _mocksmithDefaultPolicy = .strict\n        \(superclassInitialization)\(witnessRegistryResolution)\(recording)\n    }"
    }

    var defaultsWitness: String {
        guard !declaration.signature.parameterClause.parameters.contains(where: { $0.firstName.text == "defaults" }) else {
            return ""
        }
        var parameterClause = rewriteType(witnessParameters, replacements: replacements, mockType: mockType)
        parameterClause.insert(
            contentsOf: parameterClause == "()" ? "defaults _mocksmithDefaults: Mocksmith::MockDefaultPolicy" : ", defaults _mocksmithDefaults: Mocksmith::MockDefaultPolicy",
            at: parameterClause.index(before: parameterClause.endIndex)
        )
        let effects = declaration.signature.effectSpecifiers.map { " " + rewriteType($0, replacements: replacements, mockType: mockType) } ?? ""
        let attributes = declaration.attributes.compactMap { attribute -> String? in
            guard let attribute = attribute.as(AttributeSyntax.self) else {
                return nil
            }
            let name = attribute.attributeName.trimmedDescription.split(separator: ".").last
            return name == "objc" ? nil : attribute.trimmedDescription
        }.joined(separator: "\n    ")
        let attributePrefix = attributes.isEmpty ? "" : "    " + attributes + "\n"
        let ignored = Set(["required", "public", "package", "internal", "fileprivate", "private"])
        let modifiers = declaration.modifiers.map(\.trimmedDescription).filter { !ignored.contains($0) && $0 != "optional" }.joined(separator: " ")
        let modifierPrefix = modifiers.isEmpty ? "" : modifiers + " "
        return "\(attributePrefix)    \(access)\(modifierPrefix)init\(declaration.optionalMark?.text ?? "")\(genericClause)\(parameterClause)\(effects)\(whereClause) {\n        _mocksmithDefaultPolicy = _mocksmithDefaults\n        \(superclassInitialization)\(witnessRegistryResolution)\(recording)\n    }"
    }

    var configurationWitness: String {
        guard !declaration.signature.parameterClause.parameters.contains(where: { ["defaults", "configure"].contains($0.firstName.text) }) else {
            return ""
        }
        var parameterClause = rewriteType(witnessParameters, replacements: replacements, mockType: mockType)
        let appended = "defaults _mocksmithDefaults: Mocksmith::MockDefaultPolicy = .strict, configure _mocksmithConfigure: (\(mockType)) -> Swift::Void"
        parameterClause.insert(
            contentsOf: parameterClause == "()" ? appended : ", " + appended,
            at: parameterClause.index(before: parameterClause.endIndex)
        )
        let effects = declaration.signature.effectSpecifiers.map { " " + rewriteType($0, replacements: replacements, mockType: mockType) } ?? ""
        let attributes = declaration.attributes.compactMap { attribute -> String? in
            guard let attribute = attribute.as(AttributeSyntax.self) else {
                return nil
            }
            let name = attribute.attributeName.trimmedDescription.split(separator: ".").last
            return name == "objc" ? nil : attribute.trimmedDescription
        }.joined(separator: "\n    ")
        let attributePrefix = attributes.isEmpty ? "" : "    " + attributes + "\n"
        let ignored = Set(["required", "public", "package", "internal", "fileprivate", "private", "optional"])
        let modifiers = declaration.modifiers.map(\.trimmedDescription).filter { !ignored.contains($0) }.joined(separator: " ")
        let modifierPrefix = modifiers.isEmpty ? "" : modifiers + " "
        return "\(attributePrefix)    \(access)\(modifierPrefix)init\(declaration.optionalMark?.text ?? "")\(genericClause)\(parameterClause)\(effects)\(whereClause) {\n        _mocksmithDefaultPolicy = _mocksmithDefaults\n        \(superclassInitialization)\(witnessRegistryResolution)\(recording)\n        _mocksmithConfigure(self)\n    }"
    }

    var verifyFactory: String {
        let availabilityPrefix = availability.isEmpty ? "" : availability.split(separator: "\n").map { "        " + $0 }.joined(separator: "\n") + "\n"
        if isTransient {
            return availabilityPrefix + """
                    \(access)\(factoryIsolation)func initializer\(genericClause)(\(transientArguments))\(whereClause) {
                        \(registryResolution)_mocksmithReport(\(channelReference).verification(count: _mocksmithCount))
                    }
            """
        }
        return availabilityPrefix + """
                \(access)\(factoryIsolation)func initializer\(genericClause)(\(matcherDeclarations))\(whereClause) {
                    \(registryResolution)_mocksmithReport(\(channelReference).verification(matching: \(matcherClosure), count: _mocksmithCount))
                }
        """
    }

    var callsFactory: String {
        guard !isTransient else {
            return ""
        }
        let availabilityPrefix = availability.isEmpty ? "" : availability.split(separator: "\n").map { "        " + $0 }.joined(separator: "\n") + "\n"
        return availabilityPrefix + """
                \(access)\(factoryIsolation)func initializer\(genericClause)(\(matcherDeclarations)) -> Mocksmith::CallHistory<\(argumentsType)>\(whereClause) {
                    \(registryResolution)return \(channelReference).callHistory(matching: \(matcherClosure))
                }
        """
    }

    var orderFactory: String {
        let availabilityPrefix = availability.isEmpty ? "" : availability.split(separator: "\n").map { "        " + $0 }.joined(separator: "\n") + "\n"
        if isTransient {
            return availabilityPrefix + """
                    \(access)\(factoryIsolation)func initializer\(genericClause)(\(transientArguments))\(whereClause) {
                        \(registryResolution)_mocksmithOrder._append(
                            source: _mocksmithMock,
                            invocations: { [_mocksmithMock] in _mocksmithMock._mocksmithOrderedInvocations },
                            member: "\(displayName)",
                            isRecorded: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference).matchesInvocation(sequence: sequence) },
                            matches: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference).matchesInvocation(sequence: sequence) },
                            markVerified: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference)._mocksmithMarkVerified(sequence: sequence) }
                        )
                    }
            """
        }
        return availabilityPrefix + """
                \(access)\(factoryIsolation)func initializer\(genericClause)(\(matcherDeclarations))\(whereClause) {
                    \(registryResolution)_mocksmithOrder._append(
                        source: _mocksmithMock,
                        invocations: { [_mocksmithMock] in _mocksmithMock._mocksmithOrderedInvocations },
                        member: "\(displayName)",
                        isRecorded: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference).matchesInvocation(sequence: sequence) },
                        matches: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference).matchesInvocation(sequence: sequence, matching: \(matcherClosure)) },
                        markVerified: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference)._mocksmithMarkVerified(sequence: sequence) }
                    )
                }
        """
    }
}
