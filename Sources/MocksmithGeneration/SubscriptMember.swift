import Foundation
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// Models generated channels, accessors, and factories for a subscript requirement.
/// Models generated channels, accessors, and factories for a subscript requirement.
///
/// Every value derived from the declaration is computed once in `init`; the
/// factories below read them many times while rendering.
struct SubscriptMember {
    enum Kind { case get, set }
    let declaration: SubscriptDeclSyntax
    let kind: Kind
    let index: Int
    let access: String
    let parameters: [ParameterInfo]
    let witnessParameters: FunctionParameterClauseSyntax
    let valueType: String
    let isReadWrite: Bool
    let factoryIsolation: String
    let replacements: [String: String]
    let mockType: String
    let getterHeader: String
    private let getterEffects: AccessorEffectSpecifiersSyntax?
    let availability: String
    let witnessAttributes: String
    let isVoidResult: Bool
    let isStatic: Bool
    let isTransient: Bool
    let opaqueParameters: [(name: String, constraint: String)]
    let isGeneric: Bool
    let usesRegistry: Bool
    private let generics: GenericParameters
    let genericTypes: [String]
    let packGenericNames: [String]
    let genericClause: String
    let whereClause: String
    let signatureIdentifierSource: String
    let isAsync: Bool
    let isThrowing: Bool
    let typedError: String?
    let channelName: String
    let displayName: String
    let argumentsFieldCount: Int
    let argumentsType: String
    let outputType: String
    let channelType: String
    let matcherDeclarations: String
    /// Set for overloads that differ only in their result type, like `FunctionMember`'s.
    var disambiguatesReturnType = false

    init(
        declaration: SubscriptDeclSyntax,
        kind: Kind,
        index: Int,
        access: String,
        replacements: [String: String],
        mockType: String,
        factoryIsolation: String
    ) {
        self.declaration = declaration
        self.kind = kind
        self.index = index
        self.access = access
        self.replacements = replacements
        self.mockType = mockType
        self.factoryIsolation = factoryIsolation

        let declaredParameters = Array(declaration.parameterClause.parameters)
        var opaqueNamesByPosition: [Int: String] = [:]
        opaqueParameters = declaredParameters.enumerated().compactMap { position, parameter in
            let opaque = opaqueParameterType(parameter.type, position: position, replacements: replacements, mockType: mockType)
            opaqueNamesByPosition[position] = opaque?.name
            return opaque
        }
        isReadWrite = hasSetter(declaration.accessorBlock)
        // The setter's own `newValue` would hide a parameter of that name.
        let localNames = localParameterNames(of: declaredParameters, genericParameters: declaration.genericParameterClause, positionalPrefix: "index", reserved: isReadWrite ? ["newValue"] : [])
        witnessParameters = witnessParameterClause(declaration.parameterClause, localNames: localNames, opaqueNames: opaqueNamesByPosition, isSubscript: true)
        parameters = declaredParameters.enumerated().map { position, parameter in
            ParameterInfo(
                declared: parameter,
                position: position,
                local: localNames[position],
                opaqueName: opaqueNamesByPosition[position],
                replacements: replacements,
                mockType: mockType
            )
        }

        valueType = rewriteType(recordedType(declaration.returnClause.type), replacements: replacements, mockType: mockType)
        isVoidResult = isVoidType(declaration.returnClause.type, replacements: replacements)
        let getter: AccessorDeclSyntax? = {
            guard let block = declaration.accessorBlock, case let .accessors(list) = block.accessors else {
                return nil
            }
            return list.first { $0.accessorSpecifier.text == "get" }
        }()
        getterHeader = getter.map { accessorHeader($0, replacements: replacements, mockType: mockType) } ?? "get"
        getterEffects = getter?.effectSpecifiers
        let effects = DeclaredEffects(getter?.effectSpecifiers, replacements: replacements, mockType: mockType)
        isAsync = effects.isAsync
        isThrowing = effects.isThrowing
        typedError = effects.typedError
        availability = availabilityAttributes(declaration.attributes)
        witnessAttributes = witnessAttributePrefix(declaration.attributes, indentation: "    ")

        isStatic = declaration.modifiers.contains { ["static", "class"].contains($0.name.text) }
        isTransient = isTransientRequirement(declaration)
        isGeneric = declaration.genericParameterClause != nil || !opaqueParameters.isEmpty
        usesRegistry = isGeneric || !availability.isEmpty

        generics = GenericParameters(declaration.genericParameterClause, opaque: opaqueParameters, replacements: replacements, mockType: mockType)
        genericTypes = generics.types
        packGenericNames = generics.packNames
        genericClause = generics.clause
        whereClause = declaration.genericWhereClause.map { " " + rewriteType($0, replacements: replacements, mockType: mockType) } ?? ""

        let modifiers = declaration.modifiers.map(\.trimmedDescription).filter { !["public", "package", "internal", "fileprivate", "private"].contains($0) }.joined(separator: " ")
        signatureIdentifierSource = [
            modifiers,
            declaration.genericParameterClause?.trimmedDescription ?? "",
            declaration.parameterClause.trimmedDescription,
            declaration.returnClause.trimmedDescription,
            declaration.genericWhereClause?.trimmedDescription ?? "",
            getterHeader
        ].joined(separator: "|")

        let kindName = kind == .get ? "get" : "set"
        channelName = "_mock_subscript_\(kindName)_\(stableIdentifier(signatureIdentifierSource))"
        // A subscript parameter has an argument label only when it is written before its name.
        displayName = memberDisplayName("subscript", labels: declaredParameters.map { $0.secondName == nil ? "_" : $0.firstName.text }) + ".\(kindName)"
        argumentsFieldCount = parameters.count + (kind == .set ? 1 : 0)
        outputType = kind == .get ? valueType : "Swift::Void"
        matcherDeclarations = (parameters.map(\.declaration) + (kind == .set ? ["value: Mocksmith::Parameter<\(valueType)>"] : [])).joined(separator: ", ")

        if isTransient, argumentsFieldCount > 1 {
            argumentsType = "_MockArguments_\(stableIdentifier(displayName + signatureIdentifierSource))"
        } else if kind == .get, parameters.count == 1, parameters[0].isPack {
            argumentsType = "(\(parameters[0].type))"
        } else {
            let fields = parameters.map { "\(argumentLabel($0.local)): \($0.type)" } + (kind == .set ? ["newValue: \(valueType)"] : [])
            argumentsType = switch fields.count {
                case 0: "Swift::Void"
                case 1: parameters.first?.type ?? valueType
                default: "(" + fields.joined(separator: ", ") + ")"
            }
        }
        channelType = "Mocksmith::\(isTransient ? "TransientMockMember" : "MockMember")<\(argumentsType), Swift::Void, \(outputType)>"
    }

    /// The setter counterpart of a getter member, sharing its declaration.
    private var setterMember: Self {
        Self(declaration: declaration, kind: .set, index: index, access: access, replacements: replacements, mockType: mockType, factoryIsolation: factoryIsolation)
    }

    /// Requirements that share a key would declare helpers that differ at most in
    /// their value type. Count-only helpers record no argument types.
    var helperKeys: Set<String> {
        let recorded = parameters.map { "\($0.external):\($0.type)" }
        let name = kind == .get ? "subscriptGet" : "subscriptSet"
        return Set([recorded, isTransient ? countOnlyLabels(parameters) : recorded].map { arguments in
            canonicalizeGenerics(genericNames, in: "\(isStatic ? "static " : "")\(name)\(genericClause)(\(arguments.joined(separator: ",")))\(whereClause)")
        })
    }

    /// Overloads with equal helper keys are told apart by this type.
    var resultKey: String {
        canonicalizeGenerics(genericNames, in: valueType)
    }

    private var genericNames: [String] {
        (declaration.genericParameterClause?.parameters.map(\.name.text) ?? []) + opaqueParameters.map(\.name)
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

    static func isSupported(_ declaration: SubscriptDeclSyntax) -> Bool {
        true
    }

    static func make(_ declaration: SubscriptDeclSyntax, index: Int, access: String, replacements: [String: String], mockType: String, factoryIsolation: String) -> [Self] {
        guard isSupported(declaration) else {
            return []
        }
        let getter = Self(declaration: declaration, kind: .get, index: index, access: access, replacements: replacements, mockType: mockType, factoryIsolation: factoryIsolation)
        return getter.isReadWrite ? [getter, getter.setterMember] : [getter]
    }

    var defaultFallback: String {
        isStatic || isThrowing ? "" : defaultResultArgument(channel: witnessChannelReference)
    }

    var channelConstructor: String {
        "\(channelType)(name: \"\(displayName)\")"
    }

    var registryResolution: String {
        guard usesRegistry else {
            return ""
        }
        if isStatic {
            return "\(registrySetup)let _mocksmithMember: \(channelType) = Mocksmith::StaticMockRegistry.shared.member(owner: _mocksmithMock, key: \"\(channelName)\", typeIDs: \(registryTypes)) { \(channelConstructor) }\n            "
        }
        return "\(registrySetup)let _mocksmithMember: \(channelType) = _mocksmithMock._genericMockRegistry.member(key: \"\(channelName)\", typeIDs: \(registryTypes)) { \(channelConstructor) }\n            "
    }

    var witnessRegistryResolution: String {
        guard usesRegistry else {
            return ""
        }
        if isStatic {
            return "\(registrySetup)let _mocksmithMember: \(channelType) = Mocksmith::StaticMockRegistry.shared.member(owner: Self.self, key: \"\(channelName)\", typeIDs: \(registryTypes)) { \(channelConstructor) }\n            "
        }
        return "\(registrySetup)let _mocksmithMember: \(channelType) = _genericMockRegistry.member(key: \"\(channelName)\", typeIDs: \(registryTypes)) { \(channelConstructor) }\n            "
    }

    var channelReference: String {
        usesRegistry ? "_mocksmithMember" : "_mocksmithMock.\(channelName)"
    }

    var witnessChannelReference: String {
        usesRegistry ? "_mocksmithMember" : channelName
    }

    var argumentsStructDeclaration: String? {
        guard isTransient, argumentsFieldCount > 1 else {
            return nil
        }
        let fields = parameters.map { ($0.local, $0.type) } + (kind == .set ? [("newValue", valueType)] : [])
        let prefix = availability.isEmpty ? "" : availability.split(separator: "\n").map { "    " + $0 }.joined(separator: "\n") + "\n"
        return prefix + "    \(access)\(factoryIsolation)struct \(argumentsType): ~Copyable {\n" + fields.map { "        let \($0.0): \($0.1)" }.joined(separator: "\n") + "\n    }"
    }

    var specificity: String {
        if kind == .get, parameters.count == 1, parameters[0].isPack {
            return "specificity"
        }
        let parts = parameters.map { "\($0.matcher).specificity" } + (kind == .set ? ["value.specificity"] : [])
        return parts.isEmpty ? "0" : parts.joined(separator: " + ")
    }

    var matcherClosure: String {
        if kind == .get, parameters.count == 1, let parameter = parameters.first, parameter.isPack {
            return "{ arguments in var result = true; for (argument, matcher) in repeat (each arguments, each \(parameter.matcher)) { result = result && matcher.matches(argument) }; return result }"
        }
        var parts = parameters.map { parameter in
            let argument = argumentsFieldCount == 1 ? "arguments" : "arguments.\(parameter.local)"
            return "\(parameter.matcher).matches(\(argument))"
        }
        if kind == .set {
            parts.append("value.matches(\(newValueAccess))")
        }
        return parts.isEmpty ? "{ _ in true }" : "{ arguments in " + parts.joined(separator: " && ") + " }"
    }

    /// A setter without index parameters records the new value alone rather than in a tuple.
    private var newValueAccess: String {
        argumentsFieldCount == 1 ? "arguments" : "arguments.newValue"
    }

    var invocationArguments: String {
        if isTransient, argumentsFieldCount > 1 {
            let fields = parameters.map(\.aggregateField) + (kind == .set ? ["newValue: newValue"] : [])
            return "\(argumentsType)(\(fields.joined(separator: ", ")))"
        }
        if kind == .get, parameters.count == 1, parameters[0].isPack {
            return "(repeat each \(parameters[0].local))"
        }
        let fields = parameters.map(\.aggregateField) + (kind == .set ? ["newValue: newValue"] : [])
        if fields.isEmpty {
            return "()"
        }
        if fields.count == 1 {
            return parameters.first?.argument ?? "newValue"
        }
        return "(" + fields.joined(separator: ", ") + ")"
    }

    var answerType: String {
        guard !parameters.contains(where: \.isPack) else {
            return "Swift::Never"
        }
        let ownership = isTransient ? "borrowing " : ""
        let effects = (isAsync ? " async" : "") + (isThrowing ? " throws" : "")
        return answerIsolation(isAsync: isAsync) + "(" + parameters.map { ownership + $0.deliveredType }.joined(separator: ", ") + ")\(effects) -> \(valueType)"
    }

    var answerAdapter: String {
        guard !parameters.contains(where: \.isPack) else {
            return "_mocksmithNoAnswer"
        }
        let values: [String] = if parameters.count == 1, parameters[0].isPack {
            ["repeat each arguments"]
        } else if parameters.count == 1 {
            ["arguments"]
        } else {
            parameters.map { "arguments.\($0.local)" }
        }
        let prefix = (isThrowing ? "try " : "") + (isAsync ? "await " : "")
        let runtimeParameters = isAsync ? "arguments" : "arguments, _"
        return "{ answer in .answering { \(runtimeParameters) in \(prefix)answer(\(values.joined(separator: ", "))) } }"
    }

    var witness: String {
        guard kind == .get else {
            return ""
        }
        let whereClause = declaration.genericWhereClause.map { rewriteType($0, replacements: replacements, mockType: mockType) } ?? ""
        let call = "try \(isAsync ? "await " : "")\(witnessChannelReference).\(isAsync ? "invokeAsync" : "invoke")(\(invocationArguments)\(defaultFallback))"
        let getterBody = if let typedError {
            "\(witnessRegistryResolution)do { return \(call) }\n            \(typedErrorCatch(typedError))\n            catch { Swift::preconditionFailure(\"Invalid or unstubbed typed-throws member \(displayName): \\(error)\") }"
        } else if isThrowing {
            "\(witnessRegistryResolution)return \(call)"
        } else {
            "\(witnessRegistryResolution)do { return \(call) }\n            catch { Swift::preconditionFailure(\"Unstubbed nonthrowing member \(displayName): \\(error)\") }"
        }
        let getter = "\(getterHeader) {\n            \(getterBody)\n        }"
        let setterMember = self.setterMember
        let setterArgs = setterMember.invocationArguments
        let setter = isReadWrite ?
            "\n        set {\n            \(setterMember.witnessRegistryResolution)do { return try \(setterMember.witnessChannelReference).invoke(\(setterArgs)\(setterMember.defaultFallback)) }\n            catch { Swift::preconditionFailure(\"Unstubbed nonthrowing member \(setterMember.displayName): \\(error)\") }\n        }" :
            ""
        let parameterClause = rewriteType(witnessParameters, replacements: replacements, mockType: mockType)
        let modifiers = declaration.modifiers.map { $0.name.text == "class" ? "static" : $0.trimmedDescription }
            .filter { !["public", "package", "internal", "fileprivate", "private", "optional"].contains($0) }
            .joined(separator: " ")
        let witnessValueType = rewriteType(declaration.returnClause.type, replacements: replacements, mockType: mockType)
        let prefix = availability.isEmpty ? "" : availability + "\n"
        return prefix + witnessAttributes + "    \(access)\(modifiers.isEmpty ? "" : modifiers + " ")subscript\(genericClause)\(parameterClause) -> \(witnessValueType) \(whereClause){\n        \(getter)\(setter)\n    }"
    }

    var givenFactory: String {
        switch kind {
            case .get:
                if isAsync, !isTransient {
                    let failure = isThrowing ? (typedError ?? "any Swift::Error") : "Swift::Never"
                    let typeName = isThrowing ? "_MocksmithAsyncThrowingReturnStub" : "_MocksmithAsyncReturnStub"
                    let genericTypes = [argumentsType, "Swift::Void", valueType] + (isThrowing ? [failure] : []) + [answerType]
                    let handle = "\(typeName)<\(genericTypes.joined(separator: ", "))>"
                    let success = isVoidResult
                        ? "\(registryResolution)\(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: [.returnValue(())])\n                        "
                        : ""
                    return declaration(
                        "func subscriptGet\(genericClause)(\(factoryArguments(matcherDeclarations, inferred: recordedNames, handle: handleNames))) -> \(handle)\(whereClause)",
                        body: """
                        \(success)return \(handle)(
                            member: "\(displayName)",
                            apply: { outcomes in
                                \(registryResolution)return \(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: outcomes)
                            },
                            answer: \(answerAdapter)
                        )
                        """,
                        attribute: isVoidResult ? "@discardableResult" : nil
                    )
                }
                if isVoidResult {
                    let successOutcome = isTransient ? "[.producing { () }]" : "[.returnValue(())]"
                    let success = "\(registryResolution)\(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: \(successOutcome))"
                    guard isThrowing else {
                        return declaration(
                            "func subscriptGet\(genericClause)(\(factoryArguments(matcherDeclarations, inferred: recordedNames)))\(whereClause)",
                            body: success
                        )
                    }
                    let errorType = typedError ?? "any Swift::Error"
                    let prefix = isTransient
                        ? "_MocksmithThrowingProduceVoidStub"
                        : "_MocksmithThrowingVoidStub"
                    let handle = "\(prefix)<\(argumentsType), Swift::Void, \(errorType), Swift::Never>"
                    return declaration(
                        "func subscriptGet\(genericClause)(\(factoryArguments(matcherDeclarations, inferred: recordedNames, handle: handleNames))) -> \(handle)\(whereClause)",
                        body: """
                        \(success)
                        return \(handle)(
                            apply: { outcomes in
                                \(registryResolution)return \(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: outcomes)
                            },
                            answer: _mocksmithNoAnswer
                        )
                        """,
                        attribute: "@discardableResult"
                    )
                }
                let typeName: String = if isTransient {
                    isThrowing ? "_MocksmithThrowingProduceStub" : "_MocksmithProduceStub"
                } else {
                    isThrowing ? "_MocksmithThrowingReturnStub" : "_MocksmithReturnStub"
                }
                let genericTypes = [argumentsType, "Swift::Void", valueType] + (isThrowing ? [typedError ?? "any Swift::Error"] : []) + [answerType]
                let handle = "\(typeName)<\(genericTypes.joined(separator: ", "))>"
                return declaration(
                    "func subscriptGet\(genericClause)(\(factoryArguments(matcherDeclarations, inferred: recordedNames, handle: handleNames))) -> \(handle)\(whereClause)",
                    body: """
                    return \(handle)(
                        apply: { outcomes in
                            \(registryResolution)return \(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: outcomes)
                        },
                        answer: \(answerAdapter)
                    )
                    """
                )
            case .set:
                let outcomes = isTransient ? "[.producing { () }]" : "[.returnValue(())]"
                return declaration(
                    "func subscriptSet\(genericClause)(\(factoryArguments(matcherDeclarations, inferred: recordedNames)))\(whereClause)",
                    body: "\(registryResolution)\(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: \(outcomes))"
                )
        }
    }

    var verifyFactory: String {
        let signature = "func \(kind == .get ? "subscriptGet" : "subscriptSet")\(genericClause)"
        if isTransient {
            return declaration(
                "\(signature)(\(factoryArguments(countOnlyLabels(parameters).joined(separator: ", "), inferred: [])))\(whereClause)",
                body: "\(registryResolution)_mocksmithReport(\(channelReference).verification(count: _mocksmithCount))",
                usesMatchers: false
            )
        }
        return declaration(
            "\(signature)(\(factoryArguments(matcherDeclarations, inferred: recordedNames)))\(whereClause)",
            body: "\(registryResolution)_mocksmithReport(\(channelReference).verification(matching: \(matcherClosure), count: _mocksmithCount))"
        )
    }

    var callsFactory: String {
        guard !isTransient else {
            return ""
        }
        let signature = "func \(kind == .get ? "subscriptGet" : "subscriptSet")\(genericClause)"
        return declaration(
            "\(signature)(\(factoryArguments(matcherDeclarations, inferred: recordedNames))) -> Mocksmith::CallHistory<\(argumentsType)>\(whereClause)",
            body: "\(registryResolution)return \(channelReference).callHistory(matching: \(matcherClosure))"
        )
    }

    var orderFactory: String {
        let signature = "func \(kind == .get ? "subscriptGet" : "subscriptSet")\(genericClause)"
        let arguments = isTransient ? countOnlyLabels(parameters).joined(separator: ", ") : matcherDeclarations
        let source = isStatic
            ? "sourceType: _mocksmithMock, invocations: { [_mocksmithMock] in Mocksmith::StaticMockRegistry.shared.orderedInvocations(owner: _mocksmithMock) }"
            : "source: _mocksmithMock, invocations: { [_mocksmithMock] in _mocksmithMock._mocksmithOrderedInvocations }"
        let matches = isTransient
            ? "\(channelReference).matchesInvocation(sequence: sequence)"
            : "\(channelReference).matchesInvocation(sequence: sequence, matching: \(matcherClosure))"
        return declaration(
            "\(signature)(\(factoryArguments(arguments, inferred: isTransient ? [] : recordedNames)))\(whereClause)",
            body: """
            \(registryResolution)_mocksmithOrder._append(
                \(source),
                member: "\(displayName)",
                isRecorded: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference).matchesInvocation(sequence: sequence) },
                matches: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(matches) },
                markVerified: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference)._mocksmithMarkVerified(sequence: sequence) }
            )
            """,
            usesMatchers: !isTransient
        )
    }

    var performFactory: String {
        let actionType: String
        if kind == .set, !isTransient {
            actionType = "_MocksmithSetterAction<\((parameters.map(\.type) + [valueType]).joined(separator: ", "))>"
        } else {
            let ownership = isTransient ? "borrowing " : ""
            let actionTypes = parameters.map { ownership + $0.deliveredType } + (kind == .set ? [ownership + valueType] : [])
            actionType = "(" + actionTypes.joined(separator: ", ") + ") -> Swift::Void"
        }
        let actionArgs = kind == .get && parameters.count == 1 && parameters[0].isPack
            ? ["repeat each arguments"]
            : parameters.map { argumentsFieldCount == 1 ? "arguments" : "arguments.\($0.local)" } + (kind == .set ? [newValueAccess] : [])
        let leading = matcherDeclarations.isEmpty ? "" : matcherDeclarations + ", "
        let body = "\(registryResolution)\(channelReference)._mocksmithAddPerformAction(matching: \(matcherClosure), specificity: \(specificity)) { arguments, _ in action(\(actionArgs.joined(separator: ", "))) }"
        let actionLabel = parameters.contains(where: \.isPack) ? "perform action" : "_ action"
        return declaration(
            "func \(kind == .get ? "subscriptGet" : "subscriptSet")\(genericClause)(\(factoryArguments(leading + "\(actionLabel): @escaping \(actionType)", inferred: recordedNames)))\(whereClause)",
            body: body
        )
    }

    /// The generic parameters that the matchers of a helper determine.
    private var recordedNames: Set<String> {
        let names = parameters.reduce(into: Set<String>()) { $0.formUnion($1.inferableNames) }
        return kind == .set ? names.union(inferableTypeNames(in: declaration.returnClause.type)) : names
    }

    /// The generic parameters that a stub handle determines besides its matchers.
    private var handleNames: Set<String> {
        inferableTypeNames(in: declaration.returnClause.type).union(inferableTypeNames(in: getterEffects?.throwsClause?.type))
    }

    private func factoryArguments(_ arguments: String, inferred: Set<String>, handle: Set<String> = []) -> String {
        let disambiguation = disambiguatesReturnType ? ["returning _: (\(valueType)).Type"] : []
        let tokens = generics.typeTokens(
            inferred: disambiguatesReturnType ? inferred.union(inferableTypeNames(in: declaration.returnClause.type)) : inferred,
            handle: handle,
            result: mentionedTypeNames(in: declaration.returnClause.type),
            usesReturningLabel: disambiguatesReturnType
        )
        return (disambiguation + tokens + (arguments.isEmpty ? [] : [arguments])).joined(separator: ", ")
    }

    private func declaration(_ signature: String, body: String, attribute: String? = nil, usesMatchers: Bool = true) -> String {
        let setup = usesMatchers ? packMatcherSetup : ""
        let attributePrefix = attribute.map { "        \($0)\n" } ?? ""
        return (availability.isEmpty ? "" : availability.split(separator: "\n").map { "        " + $0 }.joined(separator: "\n") + "\n")
            + attributePrefix
            + "        \(access)\(factoryIsolation)\(signature) {\n            \(setup)\(body)\n        }"
    }

    var packMatcherSetup: String {
        guard parameters.count == 1, let parameter = parameters.first, parameter.isPack else {
            return ""
        }
        return "var specificity = 0\n            for matcher in repeat each \(parameter.matcher) { specificity += matcher.specificity }\n            "
    }
}
