import Foundation
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// Models generated channels, accessors, and factories for a property requirement.
struct PropertyMember {
    enum Kind { case get, set }
    let name: String
    let type: String
    /// The declared type, which keeps an implicitly unwrapped optional's `!`.
    let witnessType: String
    let kind: Kind
    let index: Int
    let access: String
    let isReadWrite: Bool
    let isStatic: Bool
    let nonisolatedModifier: String
    let factoryIsolation: String
    let getterHeader: String
    let availability: String
    let witnessAttributes: String
    let isTransient: Bool
    let isVoidResult: Bool
    let isAsync: Bool
    let isThrowing: Bool
    let typedError: String?
    /// Set for a member that an Objective-C mock inherits from `NSObject`.
    var superclassMember: NSObjectMember?
    var usesRegistry: Bool {
        !availability.isEmpty
    }

    static func isSupported(_ declaration: VariableDeclSyntax) -> Bool {
        guard declaration.bindings.count == 1, let binding = declaration.bindings.first,
              binding.pattern.is(IdentifierPatternSyntax.self), binding.typeAnnotation != nil else {
            return false
        }
        return true
    }

    static func make(_ declaration: VariableDeclSyntax, index: Int, access: String, replacements: [String: String], mockType: String, factoryIsolation: String) -> [Self] {
        guard isSupported(declaration), let binding = declaration.bindings.first,
              let pattern = binding.pattern.as(IdentifierPatternSyntax.self), let annotation = binding.typeAnnotation else {
            return []
        }
        let settable = hasSetter(binding.accessorBlock)
        let isStatic = declaration.modifiers.contains { ["static", "class"].contains($0.name.text) }
        let nonisolatedModifier = declaration.modifiers.first(where: { $0.name.text == "nonisolated" })?.trimmedDescription ?? ""
        let type = rewriteType(recordedType(annotation.type), replacements: replacements, mockType: mockType)
        let witnessType = rewriteType(annotation.type, replacements: replacements, mockType: mockType)
        let accessors: [AccessorDeclSyntax] = {
            guard let block = binding.accessorBlock, case let .accessors(list) = block.accessors else {
                return []
            }
            return Array(list)
        }()
        let getter = accessors.first { $0.accessorSpecifier.text == "get" }
        let getterHeader = getter.map { accessorHeader($0, replacements: replacements, mockType: mockType) } ?? "get"
        let effects = DeclaredEffects(getter?.effectSpecifiers, replacements: replacements, mockType: mockType)
        let availability = availabilityAttributes(declaration.attributes)
        let witnessAttributes = witnessAttributePrefix(declaration.attributes, indentation: "    ")
        let isTransient = isTransientRequirement(declaration)
        let isVoidResult = isVoidType(annotation.type, replacements: replacements)
        var result = [Self(
            name: pattern.identifier.text,
            type: type,
            witnessType: witnessType,
            kind: .get,
            index: index,
            access: access,
            isReadWrite: settable,
            isStatic: isStatic,
            nonisolatedModifier: nonisolatedModifier,
            factoryIsolation: factoryIsolation,
            getterHeader: getterHeader,
            availability: availability,
            witnessAttributes: witnessAttributes,
            isTransient: isTransient,
            isVoidResult: isVoidResult,
            isAsync: effects.isAsync,
            isThrowing: effects.isThrowing,
            typedError: effects.typedError
        )]
        if settable {
            result.append(Self(
                name: pattern.identifier.text,
                type: type,
                witnessType: witnessType,
                kind: .set,
                index: index,
                access: access,
                isReadWrite: true,
                isStatic: isStatic,
                nonisolatedModifier: nonisolatedModifier,
                factoryIsolation: factoryIsolation,
                getterHeader: getterHeader,
                availability: availability,
                witnessAttributes: witnessAttributes,
                isTransient: isTransient,
                isVoidResult: isVoidResult,
                isAsync: effects.isAsync,
                isThrowing: effects.isThrowing,
                typedError: effects.typedError
            ))
        }
        return result
    }

    var suffix: String {
        kind == .get ? "get" : "set"
    }

    private var channelPrefix: String {
        channelNamePrefix(for: name)
    }

    /// Requirements with equal keys would declare identical helpers.
    var helperKey: String {
        let setter = isTransient ? "set:Void" : "set:\(type)"
        return "\(isStatic ? "static " : "")\(name)(\(kind == .get ? "" : setter))"
    }

    var channelName: String {
        "\(channelPrefix)_\(suffix)_\(index)"
    }

    var displayName: String {
        displayName(suffix)
    }

    private func displayName(_ accessor: String) -> String {
        "\(escapedForStringLiteral(plainName(name))).\(accessor)"
    }

    var argumentsType: String {
        kind == .get ? "Swift::Void" : type
    }

    var outputType: String {
        kind == .get ? type : "Swift::Void"
    }

    var defaultFallback: String {
        isStatic || isThrowing ? "" : defaultResultArgument(channel: witnessChannelReference)
    }

    var answerType: String {
        let effects = (isAsync ? " async" : "") + (isThrowing ? " throws" : "")
        return "\(answerIsolation(isAsync: isAsync))()\(effects) -> \(type)"
    }

    var answerAdapter: String {
        let prefix = (isThrowing ? "try " : "") + (isAsync ? "await " : "")
        let runtimeParameters = isAsync ? "arguments" : "arguments, _"
        return "{ answer in .answering { \(runtimeParameters) in \(prefix)answer() } }"
    }

    var channelType: String {
        "Mocksmith::\(isTransient ? "TransientMockMember" : "MockMember")<\(argumentsType), Swift::Void, \(outputType)>"
    }

    var channelConstructor: String {
        "\(channelType)(name: \"\(displayName)\")"
    }

    var registryResolution: String {
        guard usesRegistry else {
            return ""
        }
        if isStatic {
            return "let _mocksmithMember: \(channelType) = Mocksmith::StaticMockRegistry.shared.member(owner: _mocksmithMock, key: \"\(channelName)\", types: []) { \(channelConstructor) }\n            "
        }
        return "let _mocksmithMember: \(channelType) = _mocksmithMock._genericMockRegistry.member(key: \"\(channelName)\", types: []) { \(channelConstructor) }\n            "
    }

    var witnessRegistryResolution: String {
        guard usesRegistry else {
            return ""
        }
        if isStatic {
            return "let _mocksmithMember: \(channelType) = Mocksmith::StaticMockRegistry.shared.member(owner: Self.self, key: \"\(channelName)\", types: []) { \(channelConstructor) }\n            "
        }
        return "let _mocksmithMember: \(channelType) = _genericMockRegistry.member(key: \"\(channelName)\", types: []) { \(channelConstructor) }\n            "
    }

    var channelReference: String {
        usesRegistry ? "_mocksmithMember" : "_mocksmithMock.\(channelName)"
    }

    var witnessChannelReference: String {
        usesRegistry ? "_mocksmithMember" : channelName
    }

    var witness: String {
        guard kind == .get else {
            return ""
        }
        guard superclassMember == .overriddenOnMacOS else {
            return witness(overriding: superclassMember == .overridden)
        }
        // The generator doesn't know the platform it generates for.
        return "    #if os(macOS)\n\(witness(overriding: true))\n    #else\n\(witness(overriding: false))\n    #endif"
    }

    private func witness(overriding overridesSuperclass: Bool) -> String {
        let call = "try \(isAsync ? "await " : "")\(witnessChannelReference).\(isAsync ? "invokeAsync" : "invoke")(\(kind == .get ? "()" : "newValue")\(defaultFallback))"
        let getterBody = if let typedError {
            "\(witnessRegistryResolution)do { return \(call) }\n            \(typedErrorCatch(typedError))\n            catch { Swift::preconditionFailure(\"Invalid or unstubbed typed-throws member \(displayName("get")): \\(error)\") }"
        } else if isThrowing {
            "\(witnessRegistryResolution)return \(call)"
        } else {
            "\(witnessRegistryResolution)do { return \(call) }\n            catch { Swift::preconditionFailure(\"Unstubbed nonthrowing member \(displayName("get")): \\(error)\") }"
        }
        let getter = "\(getterHeader) {\n            \(getterBody)\n        }"
        let setterChannel = usesRegistry ? "_mocksmithMember" : "\(channelPrefix)_set_\(index)"
        let setterResolution: String
        if usesRegistry {
            let setterType = "Mocksmith::\(isTransient ? "TransientMockMember" : "MockMember")<\(type), Swift::Void, Swift::Void>"
            if isStatic {
                setterResolution =
                    "let _mocksmithMember: \(setterType) = Mocksmith::StaticMockRegistry.shared.member(owner: Self.self, key: \"\(channelPrefix)_set_\(index)\", types: []) { \(setterType)(name: \"\(displayName("set"))\") }\n            "
            } else {
                setterResolution = "let _mocksmithMember: \(setterType) = _genericMockRegistry.member(key: \"\(channelPrefix)_set_\(index)\", types: []) { \(setterType)(name: \"\(displayName("set"))\") }\n            "
            }
        } else {
            setterResolution = ""
        }
        let setterFallback = isStatic ? "" : defaultResultArgument(channel: setterChannel)
        let setter = isReadWrite ?
            "\n        set {\n            \(setterResolution)do { return try \(setterChannel).invoke(newValue\(setterFallback)) }\n            catch { Swift::preconditionFailure(\"Unstubbed nonthrowing member \(displayName("set")): \\(error)\") }\n        }" :
            ""
        let prefix = availability.isEmpty ? "" : availability + "\n"
        return prefix + witnessAttributes + "    \(access)\(overridesSuperclass ? "override " : "")\(nonisolatedModifier.isEmpty ? "" : nonisolatedModifier + " ")\(isStatic ? "static " : "")var \(name): \(witnessType) {\n        \(getter)\(setter)\n    }"
    }

    var givenFactory: String {
        switch kind {
            case .get:
                if isAsync, !isTransient {
                    let failure = isThrowing ? (typedError ?? "any Swift::Error") : "Swift::Never"
                    let typeName = isThrowing ? "_MocksmithAsyncThrowingReturnStub" : "_MocksmithAsyncReturnStub"
                    let genericTypes = ["Swift::Void", "Swift::Void", type] + (isThrowing ? [failure] : []) + [answerType]
                    let handle = "\(typeName)<\(genericTypes.joined(separator: ", "))>"
                    let success = isVoidResult
                        ? "\(registryResolution)\(channelReference).addStub(matching: { _ in true }, specificity: 0, outcomes: [.returnValue(())])\n                        "
                        : ""
                    return declaration(
                        "var \(name): \(handle)",
                        body: """
                        \(success)return \(handle)(
                            member: "\(displayName)",
                            apply: { outcomes in
                                \(registryResolution)return \(channelReference).addStub(matching: { _ in true }, specificity: 0, outcomes: outcomes)
                            },
                            answer: \(answerAdapter)
                        )
                        """
                    )
                }
                if isVoidResult {
                    let successOutcome = isTransient ? "[.producing { () }]" : "[.returnValue(())]"
                    let success = "\(registryResolution)\(channelReference).addStub(matching: { _ in true }, specificity: 0, outcomes: \(successOutcome))"
                    guard isThrowing else {
                        return declaration("var \(name): Swift::Void", body: success)
                    }
                    let errorType = typedError ?? "any Swift::Error"
                    let prefix = isTransient
                        ? "_MocksmithThrowingProduceVoidStub"
                        : "_MocksmithThrowingVoidStub"
                    let handle = "\(prefix)<Swift::Void, Swift::Void, \(errorType), \(answerType)>"
                    return declaration(
                        "var \(name): \(handle)",
                        body: """
                        \(success)
                        return \(handle)(
                            apply: { outcomes in
                                \(registryResolution)return \(channelReference).addStub(matching: { _ in true }, specificity: 0, outcomes: outcomes)
                            },
                            answer: \(answerAdapter)
                        )
                        """
                    )
                }
                let typeName: String = if isTransient {
                    isThrowing ? "_MocksmithThrowingProduceStub" : "_MocksmithProduceStub"
                } else {
                    isThrowing ? "_MocksmithThrowingReturnStub" : "_MocksmithReturnStub"
                }
                let genericTypes = ["Swift::Void", "Swift::Void", type] + (isThrowing ? [typedError ?? "any Swift::Error"] : []) + [answerType]
                let handle = "\(typeName)<\(genericTypes.joined(separator: ", "))>"
                return declaration(
                    "var \(name): \(handle)",
                    body: """
                    return \(handle)(
                        apply: { outcomes in
                            \(registryResolution)return \(channelReference).addStub(matching: { _ in true }, specificity: 0, outcomes: outcomes)
                        },
                        answer: \(answerAdapter)
                    )
                    """
                )
            case .set:
                let outcomes = isTransient ? "[.producing { () }]" : "[.returnValue(())]"
                return declaration(
                    "func \(name)(set matching: Mocksmith::Parameter<\(type)>)",
                    body: "\(registryResolution)\(channelReference).addStub(matching: { matching.matches($0) }, specificity: matching.specificity, outcomes: \(outcomes))"
                )
        }
    }

    var verifyFactory: String {
        switch kind {
            case .get:
                let verification = isTransient
                    ? "\(channelReference).verification(count: _mocksmithCount)"
                    : "\(channelReference).verification(matching: { _ in true }, count: _mocksmithCount)"
                return declaration("func \(name)()", body: "\(registryResolution)_mocksmithReport(\(verification))")
            case .set:
                let signature = isTransient
                    ? "func \(name)(set: Swift::Void = ())"
                    : "func \(name)(set matching: Mocksmith::Parameter<\(type)>)"
                let verification = isTransient
                    ? "\(channelReference).verification(count: _mocksmithCount)"
                    : "\(channelReference).verification(matching: { matching.matches($0) }, count: _mocksmithCount)"
                return declaration(signature, body: "\(registryResolution)_mocksmithReport(\(verification))")
        }
    }

    var callsFactory: String {
        guard !isTransient else {
            return ""
        }
        switch kind {
            case .get:
                return declaration(
                    "func \(name)() -> Mocksmith::CallHistory<Swift::Void>",
                    body: "\(registryResolution)return \(channelReference).callHistory(matching: { _ in true })"
                )
            case .set:
                return declaration(
                    "func \(name)(set matching: Mocksmith::Parameter<\(type)>) -> Mocksmith::CallHistory<\(type)>",
                    body: "\(registryResolution)return \(channelReference).callHistory(matching: { matching.matches($0) })"
                )
        }
    }

    var stateFactory: String {
        guard kind == .get, !isTransient else {
            return ""
        }

        let failure = isThrowing ? (typedError ?? "any Swift::Error") : "Swift::Never"
        let initialType = isThrowing ? "Swift::Result<\(type), \(failure)>" : type
        let controllerType = "Mocksmith::MockPropertyState<\(type), \(failure)>"
        let valueExpression = isThrowing ? "try state.get()" : "state.value"
        let outcome = isAsync
            ? ".asyncAnswer { _ in \(valueExpression) }"
            : ".answer { _, _ in \(valueExpression) }"
        let controller = "let state = \(controllerType)(initial: initial)"

        let getterRegistration = """
        do {
                \(registryResolution)\(channelReference).addStub(
                    matching: { _ in true },
                    specificity: 0,
                    outcomes: [\(outcome)]
                )
            }
        """

        let setterRegistration: String
        if isReadWrite {
            let setterName = "\(channelPrefix)_set_\(index)"
            let setterType = "Mocksmith::MockMember<\(type), Swift::Void, Swift::Void>"
            let resolution: String
            let reference: String
            if usesRegistry {
                if isStatic {
                    resolution = "let _mocksmithMember: \(setterType) = Mocksmith::StaticMockRegistry.shared.member(owner: _mocksmithMock, key: \"\(setterName)\", types: []) { \(setterType)(name: \"\(displayName("set"))\") }\n                "
                } else {
                    resolution = "let _mocksmithMember: \(setterType) = _mocksmithMock._genericMockRegistry.member(key: \"\(setterName)\", types: []) { \(setterType)(name: \"\(displayName("set"))\") }\n                "
                }
                reference = "_mocksmithMember"
            } else {
                resolution = ""
                reference = "_mocksmithMock.\(setterName)"
            }
            setterRegistration = """

            do {
                \(resolution)\(reference).addStub(matching: { _ in true }, specificity: 0, outcomes: [.returnValue(())])
                \(reference)._mocksmithSetObserver { state.succeed(with: $0) }
            }
            """
        } else {
            setterRegistration = ""
        }

        return declaration(
            "var \(name): _MocksmithStateInitializer<\(initialType), \(controllerType)>",
            body: """
            _MocksmithStateInitializer { initial in
            \(controller)
            \(getterRegistration)\(setterRegistration)
            return state
            }
            """
        )
    }

    var orderFactory: String {
        let signature: String
        let matches: String
        switch kind {
            case .get:
                signature = "func \(name)()"
                matches = isTransient
                    ? "\(channelReference).matchesInvocation(sequence: sequence)"
                    : "\(channelReference).matchesInvocation(sequence: sequence, matching: { _ in true })"
            case .set:
                signature = isTransient
                    ? "func \(name)(set: Swift::Void = ())"
                    : "func \(name)(set matching: Mocksmith::Parameter<\(type)>)"
                matches = isTransient
                    ? "\(channelReference).matchesInvocation(sequence: sequence)"
                    : "\(channelReference).matchesInvocation(sequence: sequence, matching: { matching.matches($0) })"
        }
        let source = isStatic
            ? "sourceType: _mocksmithMock, invocations: { [_mocksmithMock] in Mocksmith::StaticMockRegistry.shared.orderedInvocations(owner: _mocksmithMock) }"
            : "source: _mocksmithMock, invocations: { [_mocksmithMock] in _mocksmithMock._mocksmithOrderedInvocations }"
        return declaration(
            signature,
            body: """
            \(registryResolution)_mocksmithOrder._append(
                \(source),
                member: "\(displayName)",
                matches: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(matches) },
                markVerified: { \(orderCapture(usesRegistry: usesRegistry))sequence in \(channelReference)._mocksmithMarkVerified(sequence: sequence) }
            )
            """
        )
    }

    var performFactory: String {
        switch kind {
            case .get:
                return declaration(
                    "func \(name)(_ action: @escaping () -> Swift::Void)",
                    body: "\(registryResolution)\(channelReference)._mocksmithAddPerformAction(matching: { _ in true }, specificity: 0) { _, _ in action() }"
                )
            case .set:
                let actionType = isTransient ? "(borrowing \(type)) -> Swift::Void" : "_MocksmithSetterAction<\(type)>"
                let outcomes = isTransient ? "[.producing { () }]" : "[.returnValue(())]"
                return declaration(
                    "func \(name)(set matching: Mocksmith::Parameter<\(type)>, _ action: @escaping \(actionType))",
                    body: "\(registryResolution)\(channelReference).addAction(matching: { matching.matches($0) }, specificity: matching.specificity, outcomes: \(outcomes), action: action)"
                )
        }
    }

    private func declaration(_ signature: String, body: String) -> String {
        (availability.isEmpty ? "" : availability.split(separator: "\n").map { "        " + $0 }.joined(separator: "\n") + "\n")
            + "        \(access)\(factoryIsolation)\(signature) {\n            \(body)\n        }"
    }
}
