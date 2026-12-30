import Foundation

/// Represents a lazily produced value, error, or borrowed argument-dependent answer.
public enum TransientStubOutcome<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Output: ~Copyable
> {
    /// An asynchronous answer. It starts on the actor that called the mock.
    public typealias AsyncAnswer = nonisolated(nonsending) (borrowing Arguments) async throws -> Output

    /// Calls the closure for a new result each time the outcome is used, since a noncopyable result
    /// cannot be stored and returned again.
    case produce(() -> Output)
    /// Throws this error.
    case throwError(any Error)
    /// Computes the result on the calling thread by borrowing the arguments and `Ephemeral` values.
    case answer((borrowing Arguments, borrowing Ephemeral) throws -> Output)
    /// Awaits a result computed from the borrowed arguments. Selecting it in a synchronous invocation is
    /// a precondition failure.
    case asyncAnswer(AsyncAnswer)

    /// Creates a ``produce(_:)`` outcome.
    public static func producing(_ producer: @escaping () -> Output) -> Self {
        .produce(producer)
    }

    /// Creates a ``throwError(_:)`` outcome.
    public static func throwing(_ error: any Error) -> Self {
        .throwError(error)
    }

    /// Creates an ``answer(_:)`` outcome from a synchronous closure.
    public static func answering(
        _ answer: @escaping (borrowing Arguments, borrowing Ephemeral) throws -> Output
    ) -> Self {
        .answer(answer)
    }

    /// Creates an ``asyncAnswer(_:)`` outcome from an asynchronous closure.
    public static func answering(
        _ answer: @escaping AsyncAnswer
    ) -> Self {
        .asyncAnswer(answer)
    }
}

public struct _MocksmithTransientStubRegistration<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Output: ~Copyable
> {
    private let appendOutcomes: ([TransientStubOutcome<Arguments, Ephemeral, Output>]) -> Void

    public init(
        _ appendOutcomes: @escaping ([TransientStubOutcome<Arguments, Ephemeral, Output>]) -> Void
    ) {
        self.appendOutcomes = appendOutcomes
    }

    public func append(_ outcomes: [TransientStubOutcome<Arguments, Ephemeral, Output>]) {
        precondition(!outcomes.isEmpty, "Mock stub sequence additions need at least one outcome")
        appendOutcomes(outcomes)
    }
}
