import Foundation

/// Matches a mock argument and reports matcher specificity for configuration selection.
public struct Parameter<Value: ~Copyable> {
    private let matcher: (borrowing Value) -> Bool
    /// The rank of this matcher when several stubs or actions match: 0 for ``any``, 1 for every other
    /// matcher. A member with several parameters adds the ranks together.
    public let specificity: Int

    private init(specificity: Int, matcher: @escaping (borrowing Value) -> Bool) {
        self.specificity = specificity
        self.matcher = matcher
    }

    /// Matches every argument.
    public static var any: Self {
        .init(specificity: 0) { _ in true }
    }

    /// Matches arguments for which `predicate` returns `true`.
    ///
    /// The predicate can run several times for one call: when stubs and actions are selected, and again
    /// during verification and history reads. Keep it free of side effects.
    public static func matching(_ predicate: @escaping (borrowing Value) -> Bool) -> Self {
        .init(specificity: 1) { value in ArgumentCapture.pausing { predicate(value) } }
    }

    /// Returns whether `value` satisfies this matcher.
    public func matches(_ value: borrowing Value) -> Bool {
        matcher(value)
    }
}

public extension Parameter where Value: Copyable {
    /// Matches arguments equal to `value` according to `areEqual`, which receives the call's argument
    /// first and `value` second.
    static func value(_ value: Value, by areEqual: @escaping (Value, Value) -> Bool) -> Self {
        .init(specificity: 1) { argument in ArgumentCapture.pausing { areEqual(argument, value) } }
    }

    /// Matches any value. The captor records the argument only when a `Verify` or `VerifyInOrder`
    /// that uses this matcher succeeds, once per matching invocation.
    static func capturing(_ captor: ArgumentCaptor<Value>) -> Self {
        .init(specificity: 1) { value in
            if ArgumentCapture.isRecording {
                captor.append(value)
            }
            return true
        }
    }
}

public extension Parameter where Value: Equatable {
    /// Matches arguments equal to `value` using `==`.
    static func value(_ value: Value) -> Self {
        .value(value, by: ==)
    }
}

public extension Parameter where Value: AnyObject {
    /// Matches only the same object as `value`, compared with `===`. The matcher retains `value`.
    static func sameInstance(_ value: Value) -> Self {
        .init(specificity: 1) { $0 === value }
    }
}
