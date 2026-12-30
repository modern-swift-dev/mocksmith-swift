import Foundation
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// Models generated channels, witnesses, and factories for a function requirement.
/// Models generated channels, witnesses, and factories for a function requirement.
///
/// Every value derived from the declaration is computed once here. The factories
/// below read these stored properties repeatedly, so recomputing them per access
/// would re-walk the syntax tree dozens of times for each requirement.
struct FunctionMember {
    let declaration: FunctionDeclSyntax
    let index: Int
    let access: String
    let replacements: [String: String]
    let mockType: String
    let factoryIsolation: String

    let name: String
    let channelName: String
    let displayName: String
    let parameters: [ParameterInfo]
    let witnessParameters: FunctionParameterClauseSyntax
    let ephemeralParameters: [(local: String, type: String)]
    /// The generic parameters that the nonescaping closures' types determine.
    private let ephemeralNames: Set<String>
    let ephemeralArgumentsType: String
    let argumentsType: String
    let outputType: String
    let isStatic: Bool
    let opaqueParameters: [(name: String, constraint: String)]
    let isGeneric: Bool
    let availability: String
    let usesRegistry: Bool
    let isRethrows: Bool
    let isThrowing: Bool
    let isAsync: Bool
    let isTransient: Bool
    let typedError: String?
    let genericClause: String
    let whereClause: String
    private let generics: GenericParameters
    let genericTypes: [String]
    let packGenericNames: [String]
    let channelType: String
    let matcherDeclarations: String
    private let returnsVoid: Bool
    /// Set for overloads that differ only in their return type: every helper then
    /// takes a leading `returning:` metatype that selects the overload.
    var disambiguatesReturnType = false
    /// Set for a member that an Objective-C mock inherits from `NSObject`.
    var overridesSuperclass = false

    init(
        declaration: FunctionDeclSyntax,
        index: Int,
        access: String,
        replacements: [String: String],
        mockType: String,
        factoryIsolation: String
    ) {
        self.declaration = declaration
        self.index = index
        self.access = access
        self.replacements = replacements
        self.mockType = mockType
        self.factoryIsolation = factoryIsolation

        let signature = declaration.signature
        let declaredParameters = Array(signature.parameterClause.parameters)
        name = declaration.name.text
        channelName = "\(channelNamePrefix(for: name))_\(index)"
        displayName = memberDisplayName(name, labels: declaredParameters.map(\.firstName.text))

        var opaqueNamesByPosition: [Int: String] = [:]
        opaqueParameters = declaredParameters.enumerated().compactMap { position, parameter in
            let opaque = opaqueParameterType(parameter.type, position: position, replacements: replacements, mockType: mockType)
            opaqueNamesByPosition[position] = opaque?.name
            return opaque
        }

        let localNames = localParameterNames(of: declaredParameters, genericParameters: declaration.genericParameterClause, positionalPrefix: "argument")
        witnessParameters = witnessParameterClause(signature.parameterClause, localNames: localNames, opaqueNames: opaqueNamesByPosition)
        var parameters: [ParameterInfo] = []
        var ephemeralParameters: [(local: String, type: String)] = []
        var ephemeralNames = Set<String>()
        for (position, parameter) in declaredParameters.enumerated() {
            let info = ParameterInfo(
                declared: parameter,
                position: position,
                local: localNames[position],
                opaqueName: opaqueNamesByPosition[position],
                replacements: replacements,
                mockType: mockType
            )
            if isNonescapingClosure(parameter) {
                ephemeralNames.formUnion(inferableTypeNames(in: parameter.type))
                ephemeralParameters.append((info.local, rewriteType(forwardedClosureType(parameter.type), replacements: replacements, mockType: mockType)))
                continue
            }
            parameters.append(info)
        }
        self.parameters = parameters
        self.ephemeralParameters = ephemeralParameters
        self.ephemeralNames = ephemeralNames
        matcherDeclarations = parameters.map(\.declaration).joined(separator: ", ")

        ephemeralArgumentsType = switch ephemeralParameters.count {
            case 0: "Swift::Void"
            case 1: ephemeralParameters[0].type
            default: "(" + ephemeralParameters.map { "\(argumentLabel($0.local)): \($0.type)" }.joined(separator: ", ") + ")"
        }

        isTransient = isTransientRequirement(declaration)
        if isTransient, parameters.count > 1 {
            // Overloads and static/instance pairs share a display name, so the
            // aggregate is named after the whole declaration.
            let modifiers = declaration.modifiers.map(\.trimmedDescription)
                .filter { !["public", "package", "internal", "fileprivate", "private"].contains($0) }
            let signatureSource = [
                modifiers.joined(separator: " "),
                declaration.genericParameterClause?.trimmedDescription ?? "",
                signature.trimmedDescription,
                declaration.genericWhereClause?.trimmedDescription ?? ""
            ].joined(separator: "|")
            argumentsType = "_MockArguments_\(stableIdentifier(displayName + signatureSource))"
        } else if parameters.count == 1, parameters[0].isPack {
            argumentsType = "(\(parameters[0].type))"
        } else {
            argumentsType = switch parameters.count {
                case 0: "Swift::Void"
                case 1: parameters[0].type
                default: "(" + parameters.map { "\(argumentLabel($0.local)): \($0.type)" }.joined(separator: ", ") + ")"
            }
        }

        let returnType = signature.returnClause?.type
        outputType = returnType.map { rewriteType(recordedType($0), replacements: replacements, mockType: mockType) } ?? "Swift::Void"
        returnsVoid = returnType.map { isVoidType($0, replacements: replacements) } ?? true

        isStatic = declaration.modifiers.contains { ["static", "class"].contains($0.name.text) }
        isGeneric = declaration.genericParameterClause != nil || !opaqueParameters.isEmpty
        availability = availabilityAttributes(declaration.attributes)
        usesRegistry = isGeneric || !availability.isEmpty

        let effects = DeclaredEffects(signature.effectSpecifiers, replacements: replacements, mockType: mockType)
        isAsync = effects.isAsync
        isThrowing = effects.isThrowing
        isRethrows = effects.isRethrows
        typedError = effects.typedError

        generics = GenericParameters(declaration.genericParameterClause, opaque: opaqueParameters, replacements: replacements, mockType: mockType)
        genericClause = generics.clause
        whereClause = declaration.genericWhereClause.map { " " + rewriteType($0, replacements: replacements, mockType: mockType) } ?? ""
        genericTypes = generics.types
        packGenericNames = generics.packNames

        channelType = "Mocksmith::\(isTransient ? "TransientMockMember" : "MockMember")<\(argumentsType), \(ephemeralArgumentsType), \(outputType)>"
    }

    /// Requirements that share a key would declare helpers that differ at most in
    /// their result type. Count-only helpers record no argument types.
    var helperKeys: Set<String> {
        let recorded = parameters.map { "\($0.external):\($0.type)" }
        return Set([recorded, isTransient ? countOnlyLabels(parameters) : recorded].map { arguments in
            canonicalizeGenerics(genericNames, in: "\(isStatic ? "static " : "")\(name)\(genericClause)(\(arguments.joined(separator: ",")))\(whereClause)")
        })
    }

    /// Overloads with equal helper keys are told apart by this type.
    var resultKey: String {
        canonicalizeGenerics(genericNames, in: outputType)
    }

    private var genericNames: [String] {
        (declaration.genericParameterClause?.parameters.map(\.name.text) ?? []) + opaqueParameters.map(\.name)
    }

    var hasEphemeralDispatcher: Bool {
        !ephemeralParameters.isEmpty
    }

    var argumentsExpression: String {
        if isTransient, parameters.count > 1 {
            return "\(argumentsType)(" + parameters.map(\.aggregateField).joined(separator: ", ") + ")"
        }
        if parameters.count == 1, parameters[0].isPack {
            return "(repeat each \(parameters[0].local))"
        }
        return switch parameters.count {
            case 0: "()"
            case 1: parameters[0].argument
            default: "(" + parameters.map(\.aggregateField).joined(separator: ", ") + ")"
        }
    }

    var defaultFallback: String {
        isStatic || isThrowing ? "" : defaultResultArgument(channel: usesRegistry ? "_mocksmithMember" : channelName)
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
            return "\(registrySetup.replacingOccurrences(of: "            ", with: "        "))let _mocksmithMember: \(channelType) = Mocksmith::StaticMockRegistry.shared.member(owner: Self.self, key: \"\(channelName)\", typeIDs: \(registryTypes)) { \(channelConstructor) }\n        "
        }
        return "\(registrySetup.replacingOccurrences(of: "            ", with: "        "))let _mocksmithMember: \(channelType) = _genericMockRegistry.member(key: \"\(channelName)\", typeIDs: \(registryTypes)) { \(channelConstructor) }\n        "
    }

    var channelConstructor: String {
        "\(channelType)(name: \"\(displayName)\")"
    }

    var channelReference: String {
        usesRegistry ? "_mocksmithMember" : "_mocksmithMock.\(channelName)"
    }

    var argumentsStructDeclaration: String? {
        guard isTransient, parameters.count > 1 else {
            return nil
        }
        return availabilityPrefix(indentation: "    ") + "    \(access)\(factoryIsolation)struct \(argumentsType): ~Copyable {\n" + parameters.map { "        let \($0.local): \($0.type)" }
            .joined(separator: "\n") + "\n    }"
    }

    var matcherClosure: String {
        guard !parameters.isEmpty else {
            return "{ _ in true }"
        }
        if parameters.count == 1, let parameter = parameters.first, parameter.isPack {
            return "{ arguments in var result = true; for (argument, matcher) in repeat (each arguments, each \(parameter.matcher)) { result = result && matcher.matches(argument) }; return result }"
        }
        return "{ arguments in " + parameters.map { parameter in
            let access = parameters.count == 1 ? "arguments" : "arguments.\(parameter.local)"
            return "\(parameter.matcher).matches(\(access))"
        }.joined(separator: " && ") + " }"
    }

    var specificity: String {
        if parameters.count == 1, parameters[0].isPack {
            return "specificity"
        }
        return parameters.isEmpty ? "0" : parameters.map { "\($0.matcher).specificity" }.joined(separator: " + ")
    }

    var matcherSetup: String {
        guard parameters.count == 1, let parameter = parameters.first, parameter.isPack else {
            return ""
        }
        return "var specificity = 0\n            for matcher in repeat each \(parameter.matcher) { specificity += matcher.specificity }\n            "
    }

    var actionType: String {
        let ownership = isTransient ? "borrowing " : ""
        return switch parameters.count {
            case 0: "() -> Swift::Void"
            case 1 where parameters[0].isPack: "(\(parameters[0].type)) -> Swift::Void"
            case 1: "(\(ownership)\(parameters[0].deliveredType)) -> Swift::Void"
            default: "(" + parameters.map { ownership + $0.deliveredType }.joined(separator: ", ") + ") -> Swift::Void"
        }
    }

    var actionCall: String {
        switch parameters.count {
            case 0: "action()"
            case 1 where parameters[0].isPack: "action(repeat each arguments)"
            case 1: "action(arguments)"
            default: "action(" + parameters.map { "arguments.\($0.local)" }.joined(separator: ", ") + ")"
        }
    }

    var supportsAnswer: Bool {
        guard !isRethrows, !parameters.contains(where: \.isPack) else {
            return false
        }
        return true
    }

    var answerType: String {
        guard supportsAnswer else {
            return "Swift::Never"
        }
        let ownership = isTransient ? "borrowing " : ""
        let types = parameters.map { ownership + $0.deliveredType } + (isAsync ? [] : ephemeralParameters.map(\.type))
        let effects = if isAsync, isThrowing {
            " async throws"
        } else if isAsync {
            " async"
        } else if isThrowing {
            " throws"
        } else {
            ""
        }
        return answerIsolation(isAsync: isAsync) + "(" + types.joined(separator: ", ") + ")\(effects) -> \(outputType)"
    }

    var answerAdapter: String {
        guard supportsAnswer else {
            return "_mocksmithNoAnswer"
        }
        let retained: [String] = switch parameters.count {
            case 0: []
            case 1 where parameters[0].isPack: ["repeat each arguments"]
            case 1: ["arguments"]
            default: parameters.map { "arguments.\($0.local)" }
        }
        let ephemeral = isAsync ? [] : ephemeralParameters.map {
            ephemeralParameters.count == 1 ? "ephemeral" : "ephemeral.\($0.local)"
        }
        let prefix = (isThrowing ? "try " : "") + (isAsync ? "await " : "")
        let runtimeParameters = isAsync ? "arguments" : "arguments, ephemeral"
        return "{ answer in .answering { \(runtimeParameters) in \(prefix)answer(\((retained + ephemeral).joined(separator: ", "))) } }"
    }

    var signaturePrefix: String {
        let modifiers = declaration.modifiers.compactMap { modifier -> String? in
            if ["mutating", "nonmutating", "optional"].contains(modifier.name.text) {
                return nil
            }
            return modifier.name.text == "class" ? "static" : modifier.trimmedDescription
        }.joined(separator: " ")
        return access + (overridesSuperclass ? "override " : "") + (modifiers.isEmpty ? "" : modifiers + " ")
    }

    var witness: String {
        let signatureText = rewriteType(declaration.signature.with(\.parameterClause, witnessParameters), replacements: replacements, mockType: mockType)
        let signature = "\(signaturePrefix)func \(declaration.name.trimmedDescription)\(genericClause)\(signatureText)\(whereClause)"
        let channel = usesRegistry ? "_mocksmithMember" : channelName
        let awaitPrefix = isAsync ? "await " : ""
        let ephemeralValue = ephemeralParameters.count == 1
            ? "_ephemeral0"
            : "(" + ephemeralParameters.enumerated().map { "\(argumentLabel($0.element.local)): _ephemeral\($0.offset)" }.joined(separator: ", ") + ")"
        let invokeName = isAsync ? "invokeAsync" : "invoke"
        // An autoclosure's error belongs to the caller, unlike one from the channel,
        // so a rethrows witness evaluates its arguments before invoking the channel.
        let evaluatesArgumentsFirst = isRethrows && parameters.contains { $0.autoclosureEffects?.isThrowing == true }
        let evaluationAwait = parameters.contains { $0.autoclosureEffects?.isAsync == true } ? "await " : ""
        let evaluation = evaluatesArgumentsFirst ? "let _mocksmithArguments = try \(evaluationAwait)\(argumentsExpression)\n        " : ""
        let recordedArguments = evaluatesArgumentsFirst ? "_mocksmithArguments" : argumentsExpression
        var invocation = "try \(awaitPrefix)\(channel).\(invokeName)(\(recordedArguments)\(hasEphemeralDispatcher ? ", ephemeral: \(ephemeralValue)" : "")\(defaultFallback))"
        for (offset, parameter) in ephemeralParameters.enumerated().reversed() {
            invocation = "try \(awaitPrefix)Swift::withoutActuallyEscaping(\(parameter.local)) { _ephemeral\(offset) in \(invocation) }"
        }
        invocation = "return \(invocation)"
        let inoutParameters = isTransient && parameters.count > 1 ? parameters.filter(\.isInout) : []
        if !inoutParameters.isEmpty {
            // Forming the arguments consumes noncopyable inout values, so move them back after the call.
            let restore = inoutParameters.map { "\($0.local) = _mocksmithArguments.\($0.local)" }.joined(separator: "; ")
            invocation = "let _mocksmithArguments = \(argumentsExpression); do { let _mocksmithResult: \(outputType) = "
                + "try \(awaitPrefix)\(channel).\(invokeName)(_mocksmithArguments\(defaultFallback)); \(restore); return _mocksmithResult } catch { \(restore); throw error }"
        }
        let attributes = witnessAttributePrefix(declaration.attributes, indentation: "    ")
        if let typedError {
            return availabilityPrefix(indentation: "    ") + attributes + """
                \(signature) {
                    \(witnessRegistryResolution)\
                    do { \(invocation) }
                    \(typedErrorCatch(typedError))
                    catch { Swift::preconditionFailure("Invalid or unstubbed typed-throws member \(displayName): \\(error)") }
                }
            """.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n")
        }
        if isRethrows {
            return availabilityPrefix(indentation: "    ") + attributes + """
                \(signature) {
                    \(witnessRegistryResolution)\(evaluation)\
                    do { \(invocation) }
                    catch { Swift::preconditionFailure("Invalid or unstubbed rethrows member \(displayName): \\(error)") }
                }
            """.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n")
        }
        if isThrowing {
            return availabilityPrefix(indentation: "    ") + attributes + "    \(signature) {\n        \(witnessRegistryResolution)\(invocation)\n    }"
        }
        return availabilityPrefix(indentation: "    ") + attributes + """
            \(signature) {
                \(witnessRegistryResolution)do { \(invocation) }
                catch { Swift::preconditionFailure("Unstubbed nonthrowing member \(displayName): \\(error)") }
            }
        """.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n")
    }

    var givenFactory: String {
        if isAsync, !isTransient, !isRethrows {
            let failure = isThrowing ? (typedError ?? "any Swift::Error") : "Swift::Never"
            let typeName = isThrowing ? "_MocksmithAsyncThrowingReturnStub" : "_MocksmithAsyncReturnStub"
            let genericTypes = [argumentsType, ephemeralArgumentsType, outputType] + (isThrowing ? [failure] : []) + [answerType]
            let handle = "\(typeName)<\(genericTypes.joined(separator: ", "))>"
            let success = returnsVoid
                ? "\(registryResolution)\(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: [.returnValue(())])\n                "
                : ""
            return method(
                fluentSignature(arguments: matcherDeclarations, returning: handle, inferred: recordedNames, handle: ephemeralNames.union(handleNames)),
                body: """
                \(success)return \(handle)(
                    member: "\(displayName)",
                    apply: { outcomes in
                        \(registryResolution)return \(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: outcomes)
                    },
                    answer: \(answerAdapter)
                )
                """,
                attribute: returnsVoid ? "@discardableResult" : nil
            )
        }
        if returnsVoid {
            let successOutcome = isTransient ? "[.producing { () }]" : "[.returnValue(())]"
            let success = "\(registryResolution)\(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: \(successOutcome))"
            guard isThrowing, !isRethrows else {
                return method(
                    fluentSignature(arguments: matcherDeclarations, inferred: recordedNames),
                    body: success
                )
            }
            let errorType = typedError ?? "any Swift::Error"
            let prefix = isTransient
                ? "_MocksmithThrowingProduceVoidStub"
                : "_MocksmithThrowingVoidStub"
            let handle = "\(prefix)<\(argumentsType), \(ephemeralArgumentsType), \(errorType), \(answerType)>"
            return method(
                fluentSignature(arguments: matcherDeclarations, returning: handle, inferred: recordedNames, handle: ephemeralNames.union(handleNames)),
                body: """
                \(success)
                return \(handle)(
                    apply: { outcomes in
                        \(registryResolution)return \(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: outcomes)
                    },
                    answer: \(answerAdapter)
                )
                """,
                attribute: "@discardableResult"
            )
        }
        let throwing = isThrowing && !isRethrows
        let typeName: String = if isTransient {
            throwing ? "_MocksmithThrowingProduceStub" : "_MocksmithProduceStub"
        } else {
            throwing ? "_MocksmithThrowingReturnStub" : "_MocksmithReturnStub"
        }
        let generics = [
            argumentsType,
            ephemeralArgumentsType,
            outputType,
            throwing ? (typedError ?? "any Swift::Error") : nil,
            answerType
        ].compactMap(\.self).joined(separator: ", ")
        let handle = "\(typeName)<\(generics)>"
        return method(
            fluentSignature(arguments: matcherDeclarations, returning: handle, inferred: recordedNames, handle: ephemeralNames.union(handleNames)),
            body: """
            return \(handle)(
                apply: { outcomes in
                    \(registryResolution)return \(channelReference).addStub(matching: \(matcherClosure), specificity: \(specificity), outcomes: outcomes)
                },
                answer: \(answerAdapter)
            )
            """
        )
    }

    var verifyFactory: String {
        if isTransient {
            let labels = countOnlyLabels(parameters).joined(separator: ", ")
            return method(
                fluentSignature(arguments: labels, inferred: []),
                body: "\(registryResolution)_mocksmithReport(\(channelReference).verification(count: _mocksmithCount))",
                usesMatchers: false
            )
        }
        return method(
            fluentSignature(arguments: matcherDeclarations, inferred: recordedNames),
            body: "\(registryResolution)_mocksmithReport(\(channelReference).verification(matching: \(matcherClosure), count: _mocksmithCount))"
        )
    }

    var callsFactory: String {
        guard !isTransient else {
            return ""
        }
        return method(
            fluentSignature(arguments: matcherDeclarations, returning: "Mocksmith::CallHistory<\(argumentsType)>", inferred: recordedNames),
            body: "\(registryResolution)return \(channelReference).callHistory(matching: \(matcherClosure))"
        )
    }

    var orderFactory: String {
        let labels = isTransient
            ? countOnlyLabels(parameters).joined(separator: ", ")
            : matcherDeclarations
        let source = isStatic
            ? "sourceType: _mocksmithMock, invocations: { [_mocksmithMock] in Mocksmith::StaticMockRegistry.shared.orderedInvocations(owner: _mocksmithMock) }"
            : "source: _mocksmithMock, invocations: { [_mocksmithMock] in _mocksmithMock._mocksmithOrderedInvocations }"
        let matches = isTransient
            ? "\(channelReference).matchesInvocation(sequence: sequence)"
            : "\(channelReference).matchesInvocation(sequence: sequence, matching: \(matcherClosure))"
        return method(
            fluentSignature(arguments: labels, inferred: isTransient ? [] : recordedNames),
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
        let leading = matcherDeclarations.isEmpty ? "" : matcherDeclarations + ", "
        let body: String
        if hasEphemeralDispatcher {
            let recordableCall: String
            let ephemeralCalls = ephemeralParameters.map { ephemeralParameters.count == 1 ? "ephemeral" : "ephemeral.\($0.local)" }
            switch parameters.count {
                case 0: recordableCall = "action(" + ephemeralCalls.joined(separator: ", ") + ")"
                case 1: recordableCall = "action(" + (["arguments"] + ephemeralCalls).joined(separator: ", ") + ")"
                default: recordableCall = "action(" + (parameters.map { "arguments.\($0.local)" } + ephemeralCalls).joined(separator: ", ") + ")"
            }
            body = "\(registryResolution)\(channelReference)._mocksmithAddPerformAction(matching: \(matcherClosure), specificity: \(specificity)) { arguments, ephemeral in \(recordableCall) }"
            let actionTypes = parameters.map(\.deliveredType) + ephemeralParameters.map(\.type)
            let actionType = "(" + actionTypes.joined(separator: ", ") + ") -> Swift::Void"
            return method(fluentSignature(arguments: "\(leading)_ action: @escaping \(actionType)", inferred: recordedNames.union(ephemeralNames)), body: body)
        }
        body = "\(registryResolution)\(channelReference)._mocksmithAddPerformAction(matching: \(matcherClosure), specificity: \(specificity)) { arguments, _ in \(actionCall) }"
        let actionLabel = parameters.contains(where: \.isPack) ? "perform action" : "_ action"
        return method(fluentSignature(arguments: "\(leading)\(actionLabel): @escaping \(actionType)", inferred: recordedNames), body: body)
    }

    /// The generic parameters that the matchers of a helper determine.
    private var recordedNames: Set<String> {
        parameters.reduce(into: []) { $0.formUnion($1.inferableNames) }
    }

    /// The generic parameters that a stub handle determines besides its arguments.
    private var handleNames: Set<String> {
        let signature = declaration.signature
        return inferableTypeNames(in: signature.returnClause?.type)
            .union(inferableTypeNames(in: signature.effectSpecifiers?.throwsClause?.type))
    }

    private func fluentSignature(
        arguments: String,
        returning returnType: String? = nil,
        inferred: Set<String>,
        handle: Set<String> = []
    ) -> String {
        let disambiguation = disambiguatesReturnType ? ["returning _: (\(outputType)).Type"] : []
        let tokens = generics.typeTokens(
            inferred: disambiguatesReturnType ? inferred.union(inferableTypeNames(in: declaration.signature.returnClause?.type)) : inferred,
            handle: handle,
            result: mentionedTypeNames(in: declaration.signature.returnClause?.type),
            usesReturningLabel: disambiguatesReturnType
        )
        let parameters = (disambiguation + tokens + (arguments.isEmpty ? [] : [arguments])).joined(separator: ", ")
        let result = returnType.map { " -> \($0)" } ?? ""
        return "\(factoryIsolation)func \(name)\(genericClause)(\(parameters))\(result)\(whereClause)"
    }

    private func method(_ signature: String, body: String, attribute: String? = nil, usesMatchers: Bool = true) -> String {
        let body = (usesMatchers ? matcherSetup : "") + body
        let attributePrefix = attribute.map { "        \($0)\n" } ?? ""
        return availabilityPrefix(indentation: "        ")
            + attributePrefix
            + "        \(access)\(signature) {\n            \(body)\n        }"
    }

    private func availabilityPrefix(indentation: String) -> String {
        availability.isEmpty ? "" : availability.split(separator: "\n").map { indentation + $0 }.joined(separator: "\n") + "\n"
    }
}
