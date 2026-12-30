/// The empty case of an optional type that is only known at run time.
private protocol OptionalResult {
    static var empty: Self { get }
}

extension Optional: OptionalResult {
    fileprivate static var empty: Self {
        nil
    }
}

/// Returns `()` when `Output` is `Void` under any spelling.
private func voidResult<Output>(as _: Output.Type) -> Output? {
    Output.self == Void.self ? () as? Output : nil
}

/// The result that `policy` supplies for an unstubbed member returning `Output`, if any.
private func defaultResult<Output>(as _: Output.Type, policy: MockDefaultPolicy) -> (() -> Output)? {
    if policy == .strict {
        return nil
    }
    if let result = voidResult(as: Output.self) {
        return { result }
    }
    guard policy == .voidAndOptional, let type = Output.self as? any OptionalResult.Type, let result = type.empty as? Output else {
        return nil
    }
    return { result }
}

public extension MockMember {
    /// The result that `policy` supplies when no stub matches, decided from the real `Output` type.
    func _mocksmithDefaultResult(_ policy: MockDefaultPolicy) -> (() -> Output)? {
        defaultResult(as: Output.self, policy: policy)
    }

    /// Registers a `Perform` action, which also makes the call succeed when `Output` is `Void`.
    func _mocksmithAddPerformAction(
        matching: @escaping (Arguments) -> Bool,
        specificity: Int,
        action: @escaping (Arguments, borrowing Ephemeral) -> Void
    ) {
        if let result = voidResult(as: Output.self) {
            addAction(matching: matching, specificity: specificity, outcomes: [.returnValue(result)], action: action)
        } else {
            addAction(matching: matching, specificity: specificity, action: action)
        }
    }
}

/// A noncopyable `Output` cannot be inspected at run time, so overloads on its static type decide instead.
public extension TransientMockMember where Arguments: ~Copyable, Ephemeral: ~Copyable, Output: ~Copyable {
    @_disfavoredOverload func _mocksmithDefaultResult(_: MockDefaultPolicy) -> (() -> Output)? {
        nil
    }

    func _mocksmithDefaultResult<Wrapped: ~Copyable>(_ policy: MockDefaultPolicy) -> (() -> Output)? where Output == Wrapped? {
        policy == .voidAndOptional ? { nil } : nil
    }

    func _mocksmithAddPerformAction(
        matching: @escaping (borrowing Arguments) -> Bool,
        specificity: Int,
        action: @escaping (borrowing Arguments, borrowing Ephemeral) -> Void
    ) {
        addAction(matching: matching, specificity: specificity, action: action)
    }
}

public extension TransientMockMember where Arguments: ~Copyable, Ephemeral: ~Copyable {
    /// The result that `policy` supplies when no stub matches, decided from the real `Output` type.
    @_disfavoredOverload func _mocksmithDefaultResult(_ policy: MockDefaultPolicy) -> (() -> Output)? {
        defaultResult(as: Output.self, policy: policy)
    }

    /// Registers a `Perform` action, which also makes the call succeed when `Output` is `Void`.
    func _mocksmithAddPerformAction(
        matching: @escaping (borrowing Arguments) -> Bool,
        specificity: Int,
        action: @escaping (borrowing Arguments, borrowing Ephemeral) -> Void
    ) {
        if let result = voidResult(as: Output.self) {
            addAction(matching: matching, specificity: specificity, outcomes: [.producing { result }], action: action)
        } else {
            addAction(matching: matching, specificity: specificity, action: action)
        }
    }
}
