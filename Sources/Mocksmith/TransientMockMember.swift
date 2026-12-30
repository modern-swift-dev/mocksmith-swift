import Foundation
import Synchronization

/// Thread-safe, count-only runtime channel for transient arguments and results.
///
/// Sendable under the mock contract: mocks are test doubles, so user-supplied values, matchers, actions,
/// and answers are assumed safe to use from any thread that calls the mock.
public final class TransientMockMember<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Output: ~Copyable
>: Sendable {
    private struct State {
        var log = InvocationLog()
        // Sound: the mutex guards every access; user matchers, actions, and outcomes are registered on
        // one thread and run on invoking threads, which is the mock's documented contract.
        nonisolated(unsafe) var configuration = MockConfiguration<Arguments, Ephemeral, TransientStubOutcome<Arguments, Ephemeral, Output>>()
    }

    private let state = Mutex(State())
    private let name: String

    /// Creates an empty channel. `name` identifies the member in errors and verification messages.
    public init(name: String = "member") {
        self.name = name
    }

    /// Registers outcomes for calls whose arguments satisfy `matching`.
    ///
    /// When several stubs match, the highest `specificity` wins, then the newest. Each call that selects
    /// the stub consumes its next outcome, and the last outcome repeats.
    ///
    /// - Parameters:
    ///   - matching: Borrows a call's arguments and decides whether they select this stub.
    ///   - specificity: Ranks this stub against other matching stubs.
    ///   - outcomes: The outcomes in the order they are used. An empty array is a precondition failure.
    /// - Returns: A handle that appends outcomes to this stub. After the stubs are reset, appending does
    ///   nothing.
    @discardableResult public func addStub(
        matching: @escaping (borrowing Arguments) -> Bool,
        specificity: Int = 0,
        outcomes: [TransientStubOutcome<Arguments, Ephemeral, Output>]
    ) -> _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output> {
        precondition(!outcomes.isEmpty, "Mock stubs need at least one outcome")
        let id = state.withLock { $0.configuration.addStub(matching: matching, specificity: specificity, outcomes: outcomes) }
        return _MocksmithTransientStubRegistration { [self] outcomes in
            state.withLock { $0.configuration.appendOutcomes(outcomes, toStub: id) }
        }
    }

    /// Registers an action for calls whose arguments satisfy `matching`. It does not stub a result.
    ///
    /// At most one action runs per call: the one with the highest `specificity`, then the newest. It
    /// borrows the arguments on the calling thread, and on the caller's actor if there is one, before the
    /// stubbed outcome is produced.
    public func addAction(
        matching: @escaping (borrowing Arguments) -> Bool,
        specificity: Int = 0,
        action: @escaping (borrowing Arguments, borrowing Ephemeral) -> Void
    ) {
        state.withLock { $0.configuration.addAction(matching: matching, specificity: specificity, body: action) }
    }

    /// Registers an action that borrows only the arguments, for a channel without `Ephemeral` values.
    /// It does not stub a result.
    public func addAction(
        matching: @escaping (borrowing Arguments) -> Bool,
        specificity: Int = 0,
        action: @escaping (borrowing Arguments) -> Void
    ) where Ephemeral == Void {
        addAction(matching: matching, specificity: specificity) { arguments, _ in
            action(arguments)
        }
    }

    /// Registers an action together with fallback outcomes that share one matcher, evaluated once per
    /// call. The outcomes apply only when no stub from `addStub` matches. An empty `outcomes` array is a
    /// precondition failure.
    public func addAction(
        matching: @escaping (borrowing Arguments) -> Bool,
        specificity: Int = 0,
        outcomes: [TransientStubOutcome<Arguments, Ephemeral, Output>],
        action: @escaping (borrowing Arguments, borrowing Ephemeral) -> Void
    ) {
        precondition(!outcomes.isEmpty, "Mock stubs need at least one outcome")
        state.withLock { $0.configuration.addAction(matching: matching, specificity: specificity, outcomes: outcomes, body: action) }
    }

    /// Registers an action and fallback outcomes for a channel without `Ephemeral` values. The outcomes
    /// apply only when no stub from `addStub` matches. An empty `outcomes` array is a precondition
    /// failure.
    public func addAction(
        matching: @escaping (borrowing Arguments) -> Bool,
        specificity: Int = 0,
        outcomes: [TransientStubOutcome<Arguments, Ephemeral, Output>],
        action: @escaping (borrowing Arguments) -> Void
    ) where Ephemeral == Void {
        addAction(matching: matching, specificity: specificity, outcomes: outcomes) { arguments, _ in
            action(arguments)
        }
    }

    /// Counts a call, runs the matching action, and uses the matching stub's next outcome.
    ///
    /// - Parameters:
    ///   - arguments: The values that matchers, actions, and answers borrow. They are not stored.
    ///   - ephemeral: Extra values passed to actions and answers.
    ///   - unstubbed: Supplies the result when no stub matches.
    /// - Returns: The produced, answered, or fallback result.
    /// - Throws: ``MockError/unstubbed(_:)`` when no stub matches and `unstubbed` is `nil`, otherwise the
    ///   stubbed error or the error thrown by the answer. Selecting an asynchronous answer here is a
    ///   precondition failure.
    public func invoke(_ arguments: borrowing Arguments, ephemeral: borrowing Ephemeral, unstubbed: (() -> Output)? = nil) throws -> Output {
        guard let outcome = selectOutcome(for: arguments, ephemeral: ephemeral) else {
            if let unstubbed {
                return unstubbed()
            }
            throw MockError.unstubbed(name)
        }
        switch outcome {
            case let .produce(producer): return producer()
            case let .throwError(error): throw error
            case let .answer(answer): return try answer(arguments, ephemeral)
            case .asyncAnswer:
                preconditionFailure("Async mock answer requires async invocation")
        }
    }

    /// Counts a call and uses its stubbed outcome, for a channel without `Ephemeral` values. Throws
    /// ``MockError/unstubbed(_:)`` when no stub matches.
    public func invoke(_ arguments: borrowing Arguments) throws -> Output where Ephemeral == Void {
        try invoke(arguments, ephemeral: ())
    }

    /// Counts a call and uses its stubbed outcome, returning `unstubbed()` when no stub matches. For a
    /// channel without `Ephemeral` values.
    public func invoke(_ arguments: borrowing Arguments, unstubbed: (() -> Output)?) throws -> Output where Ephemeral == Void {
        try invoke(arguments, ephemeral: (), unstubbed: unstubbed)
    }

    /// The asynchronous form of `invoke`, which can also await asynchronous answers. It stays on the
    /// caller's actor, so matchers and actions run there.
    ///
    /// - Parameters:
    ///   - arguments: The values that matchers, actions, and answers borrow. They are not stored.
    ///   - ephemeral: Extra values passed to actions and synchronous answers.
    ///   - unstubbed: Supplies the result when no stub matches.
    /// - Returns: The produced, answered, or fallback result.
    /// - Throws: ``MockError/unstubbed(_:)`` when no stub matches and `unstubbed` is `nil`, otherwise the
    ///   stubbed error or the error thrown by the answer.
    public nonisolated(nonsending) func invokeAsync(
        _ arguments: borrowing Arguments,
        ephemeral: borrowing Ephemeral,
        unstubbed: (@Sendable () -> Output)? = nil
    ) async throws -> Output {
        guard let outcome = selectOutcome(for: arguments, ephemeral: ephemeral) else {
            if let unstubbed {
                return unstubbed()
            }
            throw MockError.unstubbed(name)
        }
        switch outcome {
            case let .produce(producer): return producer()
            case let .throwError(error): throw error
            case let .answer(answer): return try answer(arguments, ephemeral)
            case let .asyncAnswer(answer): return try await answer(arguments)
        }
    }

    /// Counts a call and awaits its stubbed outcome, for a channel without `Ephemeral` values. Throws
    /// ``MockError/unstubbed(_:)`` when no stub matches.
    public nonisolated(nonsending) func invokeAsync(_ arguments: borrowing Arguments) async throws -> Output where Ephemeral == Void {
        try await invokeAsync(arguments, ephemeral: ())
    }

    /// Counts a call and awaits its stubbed outcome, returning `unstubbed()` when no stub matches. For
    /// a channel without `Ephemeral` values.
    public nonisolated(nonsending) func invokeAsync(
        _ arguments: borrowing Arguments,
        unstubbed: (@Sendable () -> Output)?
    ) async throws -> Output where Ephemeral == Void {
        try await invokeAsync(arguments, ephemeral: (), unstubbed: unstubbed)
    }

    /// Counts a call without running actions or producing an outcome. Generated initializers use this.
    public func record() {
        state.withLock { $0.log.sequences.append(nextMockInvocationSequence()) }
    }

    var invocationCount: Int {
        state.withLock { $0.log.sequences.count }
    }

    /// The counted calls, in call order.
    public var orderedInvocations: [_MocksmithInvocation] {
        state.withLock { $0.log.invocations(of: name) }
    }

    public var _mocksmithUnverifiedInvocations: [_MocksmithInvocation] {
        state.withLock { $0.log.unverifiedInvocations(of: name) }
    }

    public func _mocksmithMarkVerified(sequence: UInt64) {
        markVerified([sequence])
    }

    /// Returns whether this channel holds the call numbered `sequence`. Arguments are not stored, so
    /// they cannot be matched.
    public func matchesInvocation(sequence: UInt64) -> Bool {
        state.withLock { $0.log.sequences.sortedIndex(of: sequence) != nil }
    }

    /// Checks the number of counted calls against `count`, whatever their arguments were. Success marks
    /// all of them as verified.
    public func verification(count: Count) -> VerificationResult {
        let snapshot = state.withLock { $0.log.sequences }
        let actual = snapshot.count
        let success = count.matches(actual)
        if success {
            markVerified(snapshot)
        }
        return .init(
            success: success,
            message: success ? "Verified \(count) for \(name)" : "Expected \(count) for \(name), got \(actual)"
        )
    }

    /// Clears the state selected by `scopes`. The default is everything; an empty array clears nothing.
    /// Clearing invocations forgets the counted calls and their verification marks.
    public func reset(_ scopes: [MockScope] = Array(MockScope.all)) {
        let scopes = Set(scopes)
        let retired = state.withLock { state in
            let retired = state.configuration
            if scopes.contains(.invocations) {
                state.log.removeAll()
            }
            state.configuration.reset(scopes)
            return retired
        }
        withExtendedLifetime(retired) {}
    }

    /// Records the invocation, runs the winning action, and returns the next outcome of the winning stub, if any.
    private func selectOutcome(
        for arguments: borrowing Arguments,
        ephemeral: borrowing Ephemeral
    ) -> TransientStubOutcome<Arguments, Ephemeral, Output>? {
        // Matchers, actions, and answers are user code that may reenter this member, so only
        // recording and snapshotting happen under the lock. Assigning the snapshot rather than returning
        // it from `withLock` avoids generic metadata lookups on every call.
        var snapshot: MockConfiguration<Arguments, Ephemeral, TransientStubOutcome<Arguments, Ephemeral, Output>>?
        state.withLock { state in
            state.log.sequences.append(nextMockInvocationSequence())
            snapshot = state.configuration
        }
        return snapshot?.select(for: arguments, ephemeral: ephemeral)?.next()
    }

    private func markVerified(_ sequences: [UInt64]) {
        state.withLock { $0.log.markVerified(sequences) }
    }
}
