import Foundation

public func _mocksmithNoAnswer<Outcome>(_ answer: Never) -> Outcome {}

/// Represents a value, error, or argument-dependent answer produced by a mock stub.
public enum StubOutcome<Arguments, Ephemeral, Output> {
    /// An asynchronous answer. It starts on the actor that called the mock.
    public typealias AsyncAnswer = nonisolated(nonsending) (Arguments) async throws -> Output

    /// Returns this value.
    case returnValue(Output)
    /// Throws this error.
    case throwError(any Error)
    /// Computes the result on the calling thread from the recorded arguments and the unrecorded
    /// `Ephemeral` values.
    case answer((Arguments, borrowing Ephemeral) throws -> Output)
    /// Awaits a result computed from the arguments. Selecting it in a synchronous invocation is a
    /// precondition failure.
    case asyncAnswer(AsyncAnswer)

    /// Creates a ``returnValue(_:)`` outcome.
    public static func returning(_ value: Output) -> Self {
        .returnValue(value)
    }

    /// Creates a ``throwError(_:)`` outcome.
    public static func throwing(_ error: any Error) -> Self {
        .throwError(error)
    }

    /// Creates an ``answer(_:)`` outcome from a synchronous closure.
    public static func answering(
        _ answer: @escaping (Arguments, borrowing Ephemeral) throws -> Output
    ) -> Self {
        .answer(answer)
    }

    /// Creates an ``asyncAnswer(_:)`` outcome from an asynchronous closure.
    public static func answering(
        _ answer: @escaping AsyncAnswer
    ) -> Self {
        .asyncAnswer(answer)
    }

    static func suspending<Failure: Error>(
        on pending: PendingCall<Arguments, Output, Failure>,
        cancellation: PendingCancellationPolicy<Failure>
    ) -> Self {
        let failure: Failure? = switch cancellation {
            case .ignore: nil
            case let .fail(with: failure): failure
        }
        return .asyncAnswer { arguments in
            try await pending.suspend(arguments, cancellationFailure: failure)
        }
    }
}

public struct _MocksmithStubRegistration<Arguments, Ephemeral, Output>: Sendable {
    private let appendOutcomes: @Sendable ([StubOutcome<Arguments, Ephemeral, Output>]) -> Void

    public init(
        _ appendOutcomes: @escaping @Sendable ([StubOutcome<Arguments, Ephemeral, Output>]) -> Void
    ) {
        self.appendOutcomes = appendOutcomes
    }

    public func append(_ outcomes: [StubOutcome<Arguments, Ephemeral, Output>]) {
        precondition(!outcomes.isEmpty, "Mock stub sequence additions need at least one outcome")
        appendOutcomes(outcomes)
    }
}
