import Foundation
import Synchronization

/// The action of a mocked setter. A closure assigned to a property escapes, but a parameter spelled with
/// a function type would not, even behind a type alias. Generic values keep a closure escaping.
public typealias _MocksmithSetterAction<each Value> = (repeat each Value) -> Void

/// Thread-safe runtime channel that records invocations and selects matching actions and stubs.
///
/// Sendable under the mock contract: mocks are test doubles, so user-supplied values, matchers, actions,
/// and answers are assumed safe to use from any thread that calls the mock.
public final class MockMember<Arguments, Ephemeral, Output>: Sendable {
    private struct State {
        /// Recorded invocations as parallel arrays: `log.sequences` and `invocationArguments`.
        var log = InvocationLog()
        // Sound: the mutex guards every access; recording arguments on the invoking thread for the test
        // that reads them is the mock's documented contract, so region checking is waived for them.
        nonisolated(unsafe) var invocationArguments: [Arguments] = []
        // Sound: the mutex guards every access; user matchers, actions, and outcomes are registered on
        // one thread and run on invoking threads, which is the mock's documented contract.
        nonisolated(unsafe) var configuration = MockConfiguration<Arguments, Ephemeral, StubOutcome<Arguments, Ephemeral, Output>>()
        var invocationGeneration: UInt64 = 0
        var invocationResets: UInt64 = 0
        var nextWaiterID: UInt64 = 0
        var invocationWaiters: [UInt64: CheckedContinuation<Void, any Error>] = [:]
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
    ///   - matching: Decides whether a call's arguments select this stub.
    ///   - specificity: Ranks this stub against other matching stubs.
    ///   - outcomes: The results in the order they are produced. An empty array is a precondition
    ///     failure.
    /// - Returns: A handle that appends outcomes to this stub. After the stubs are reset, appending does
    ///   nothing.
    @discardableResult public func addStub(
        matching: @escaping (Arguments) -> Bool,
        specificity: Int = 0,
        outcomes: [StubOutcome<Arguments, Ephemeral, Output>]
    ) -> _MocksmithStubRegistration<Arguments, Ephemeral, Output> {
        precondition(!outcomes.isEmpty, "Mock stubs need at least one outcome")
        let id = state.withLock { $0.configuration.addStub(matching: matching, specificity: specificity, outcomes: outcomes) }
        return _MocksmithStubRegistration { [self] outcomes in
            state.withLock { $0.configuration.appendOutcomes(outcomes, toStub: id) }
        }
    }

    /// Registers an action for calls whose arguments satisfy `matching`. It does not stub a result.
    ///
    /// At most one action runs per call: the one with the highest `specificity`, then the newest. It runs
    /// on the calling thread, and on the caller's actor if there is one, before the stubbed outcome is
    /// produced. `action` receives the recorded arguments and the nonescaping values that are not
    /// recorded.
    public func addAction(
        matching: @escaping (Arguments) -> Bool,
        specificity: Int = 0,
        action: @escaping (Arguments, borrowing Ephemeral) -> Void
    ) {
        state.withLock { $0.configuration.addAction(matching: matching, specificity: specificity, body: action) }
    }

    /// Registers an action that receives only the arguments, for a channel without unrecorded values.
    /// It does not stub a result.
    public func addAction(
        matching: @escaping (Arguments) -> Bool,
        specificity: Int = 0,
        action: @escaping (Arguments) -> Void
    ) where Ephemeral == Void {
        addAction(matching: matching, specificity: specificity) { arguments, _ in
            action(arguments)
        }
    }

    /// Registers an action together with fallback outcomes that share one matcher, evaluated once per
    /// call. The action competes with other actions as usual. The outcomes apply only when no stub from
    /// `addStub` matches.
    ///
    /// Generated `Perform` selectors for `Void` members use this so that adding an action also makes the
    /// call succeed. An empty `outcomes` array is a precondition failure.
    public func addAction(
        matching: @escaping (Arguments) -> Bool,
        specificity: Int = 0,
        outcomes: [StubOutcome<Arguments, Ephemeral, Output>],
        action: @escaping (Arguments, borrowing Ephemeral) -> Void
    ) {
        precondition(!outcomes.isEmpty, "Mock stubs need at least one outcome")
        state.withLock { $0.configuration.addAction(matching: matching, specificity: specificity, outcomes: outcomes, body: action) }
    }

    /// Registers an action and fallback outcomes for a channel without unrecorded values. The outcomes
    /// apply only when no stub from `addStub` matches. An empty `outcomes` array is a precondition
    /// failure.
    public func addAction(
        matching: @escaping (Arguments) -> Bool,
        specificity: Int = 0,
        outcomes: [StubOutcome<Arguments, Ephemeral, Output>],
        action: @escaping (Arguments) -> Void
    ) where Ephemeral == Void {
        addAction(matching: matching, specificity: specificity, outcomes: outcomes) { arguments, _ in
            action(arguments)
        }
    }

    /// Installs the closure that writes assignments back to a `MockState` property, replacing the previous
    /// one. It runs on every call, just before the matching action, until the actions are reset.
    public func _mocksmithSetObserver(_ observer: @escaping (Arguments) -> Void) {
        let retired = state.withLock { state in
            let retired = state.configuration.observer
            state.configuration.observer = observer
            return retired
        }
        withExtendedLifetime(retired) {}
    }

    /// Records a call, runs the matching action, and produces the matching stub's next outcome.
    ///
    /// - Parameters:
    ///   - arguments: The values to record and match.
    ///   - ephemeral: Values passed to actions and answers but not recorded.
    ///   - unstubbed: Supplies the result when no stub matches.
    /// - Returns: The stubbed, answered, or fallback result.
    /// - Throws: ``MockError/unstubbed(_:)`` when no stub matches and `unstubbed` is `nil`, otherwise the
    ///   stubbed error or the error thrown by the answer. Selecting an asynchronous answer here is a
    ///   precondition failure.
    public func invoke(_ arguments: Arguments, ephemeral: borrowing Ephemeral, unstubbed: (() -> Output)? = nil) throws -> Output {
        guard let outcome = selectOutcome(for: arguments, ephemeral: ephemeral) else {
            if let unstubbed {
                return unstubbed()
            }
            throw MockError.unstubbed(name)
        }
        switch outcome {
            case let .returnValue(value): return value
            case let .throwError(error): throw error
            case let .answer(answer): return try answer(arguments, ephemeral)
            case .asyncAnswer:
                preconditionFailure("Async mock answer requires async invocation")
        }
    }

    /// Records a call and produces its stubbed outcome, for a channel without unrecorded values. Throws
    /// ``MockError/unstubbed(_:)`` when no stub matches.
    public func invoke(_ arguments: Arguments) throws -> Output where Ephemeral == Void {
        try invoke(arguments, ephemeral: ())
    }

    /// Records a call and produces its stubbed outcome, returning `unstubbed()` when no stub matches.
    /// For a channel without unrecorded values.
    public func invoke(_ arguments: Arguments, unstubbed: (() -> Output)?) throws -> Output where Ephemeral == Void {
        try invoke(arguments, ephemeral: (), unstubbed: unstubbed)
    }

    /// The asynchronous form of `invoke`, which can also await asynchronous answers and suspended
    /// calls.
    ///
    /// It stays on the caller's actor, so matchers and actions run there and calls started in order
    /// from one actor are recorded in that order.
    ///
    /// - Parameters:
    ///   - arguments: The values to record and match.
    ///   - ephemeral: Values passed to actions and synchronous answers but not recorded.
    ///   - unstubbed: Supplies the result when no stub matches.
    /// - Returns: The stubbed, answered, or fallback result.
    /// - Throws: ``MockError/unstubbed(_:)`` when no stub matches and `unstubbed` is `nil`, otherwise the
    ///   stubbed error or the error thrown by the answer.
    public nonisolated(nonsending) func invokeAsync(
        _ arguments: Arguments,
        ephemeral: borrowing Ephemeral,
        unstubbed: (() -> Output)? = nil
    ) async throws -> Output {
        guard let outcome = selectOutcome(for: arguments, ephemeral: ephemeral) else {
            if let unstubbed {
                return unstubbed()
            }
            throw MockError.unstubbed(name)
        }
        switch outcome {
            case let .returnValue(value): return value
            case let .throwError(error): throw error
            case let .answer(answer): return try answer(arguments, ephemeral)
            case let .asyncAnswer(answer): return try await answer(arguments)
        }
    }

    /// Records a call and awaits its stubbed outcome, for a channel without unrecorded values. Throws
    /// ``MockError/unstubbed(_:)`` when no stub matches.
    public nonisolated(nonsending) func invokeAsync(_ arguments: Arguments) async throws -> Output where Ephemeral == Void {
        try await invokeAsync(arguments, ephemeral: ())
    }

    /// Records a call and awaits its stubbed outcome, returning `unstubbed()` when no stub matches. For
    /// a channel without unrecorded values.
    public nonisolated(nonsending) func invokeAsync(
        _ arguments: Arguments,
        unstubbed: (() -> Output)?
    ) async throws -> Output where Ephemeral == Void {
        try await invokeAsync(arguments, ephemeral: (), unstubbed: unstubbed)
    }

    /// Records a call without running actions or producing an outcome. Generated initializers use
    /// this.
    public func record(_ arguments: Arguments) {
        state.withLock { recordInvocation(arguments, in: &$0) }
        resumeInvocationWaiters()
    }

    /// Returns a typed, observational history for invocations matching `matching`.
    public func callHistory(matching: @escaping (Arguments) -> Bool) -> CallHistory<Arguments> {
        CallHistory(
            member: name,
            snapshot: { [self] in
                // Assigned rather than returned from `withLock`, which would look up generic metadata.
                var snapshot = CallHistorySnapshot<Arguments>(generation: 0, resets: 0, arguments: [])
                state.withLock {
                    snapshot = CallHistorySnapshot(generation: $0.invocationGeneration, resets: $0.invocationResets, arguments: $0.invocationArguments)
                }
                return snapshot
            },
            matching: matching,
            waitForChange: { [self] generation in
                try await waitForInvocationChange(after: generation)
            }
        )
    }

    func invocationCount(matching: @escaping (Arguments) -> Bool) -> Int {
        let snapshot = state.withLock { $0.invocationArguments }
        return snapshot.reduce(into: 0) {
            if matching($1) {
                $0 += 1
            }
        }
    }

    /// The recorded calls, in call order.
    public var orderedInvocations: [_MocksmithInvocation] {
        state.withLock { $0.log.invocations(of: name) }
    }

    public var _mocksmithUnverifiedInvocations: [_MocksmithInvocation] {
        state.withLock { $0.log.unverifiedInvocations(of: name) }
    }

    public func _mocksmithMarkVerified(sequence: UInt64) {
        markVerified([sequence])
    }

    /// Returns whether this channel holds the call numbered `sequence`, whatever its arguments were.
    public func matchesInvocation(sequence: UInt64) -> Bool {
        state.withLock { $0.log.sequences.sortedIndex(of: sequence) != nil }
    }

    /// Returns whether the recorded call numbered `sequence` satisfies `matching`. Returns `false` when
    /// this channel holds no such call, for example after a reset.
    public func matchesInvocation(
        sequence: UInt64,
        matching: @escaping (Arguments) -> Bool
    ) -> Bool {
        let arguments = state.withLock { state in state.log.sequences.sortedIndex(of: sequence).map { state.invocationArguments[$0] } }
        return arguments.map(matching) ?? false
    }

    /// Checks the number of recorded calls that satisfy `matching` against `count`.
    ///
    /// Success marks those calls as verified, and captors in `matching` record their arguments. Failure
    /// marks and captures nothing.
    public func verification(matching: @escaping (Arguments) -> Bool, count: Count) -> VerificationResult {
        let (sequences, arguments) = state.withLock { ($0.log.sequences, $0.invocationArguments) }
        let matches = zip(sequences, arguments).filter { matching($0.1) }
        let actual = matches.count
        let success = count.matches(actual)
        if success {
            markVerified(matches.map(\.0))
            ArgumentCapture.record { matches.forEach { _ = matching($0.1) } }
        }
        return .init(
            success: success,
            message: success ? "Verified \(count) for \(name)" : "Expected \(count) for \(name), got \(actual)"
        )
    }

    /// Clears the state selected by `scopes`. The default is everything; an empty array clears nothing.
    ///
    /// Clearing invocations forgets the recorded calls and their verification marks, so pending
    /// call-history waits count again from zero. Calls already suspended stay suspended.
    public func reset(_ scopes: [MockScope] = Array(MockScope.all)) {
        let scopes = Set(scopes)
        let (retired, waiters) = state.withLock { state in
            // User values and captured objects may reenter this member from deinit.
            let retired = (state.invocationArguments, state.configuration)
            if scopes.contains(.invocations) {
                state.log.removeAll()
                state.invocationArguments.removeAll()
                state.invocationGeneration &+= 1
                state.invocationResets &+= 1
            }
            state.configuration.reset(scopes)
            return (retired, scopes.contains(.invocations) ? drainInvocationWaiters(in: &state) : [])
        }
        withExtendedLifetime(retired) {}
        waiters.forEach { $0.resume() }
    }

    /// Records the invocation, runs the winning action, and returns the next outcome of the winning stub, if any.
    private func selectOutcome(for arguments: Arguments, ephemeral: borrowing Ephemeral) -> StubOutcome<Arguments, Ephemeral, Output>? {
        // Matchers, actions, and answers are user code that may reenter this member, so only
        // recording and snapshotting happen under the lock. Assigning the snapshot rather than returning
        // it from `withLock` avoids generic metadata lookups on every call.
        var snapshot: MockConfiguration<Arguments, Ephemeral, StubOutcome<Arguments, Ephemeral, Output>>?
        state.withLock { state in
            snapshot = state.configuration
            recordInvocation(arguments, in: &state)
        }
        let outcome = snapshot?.select(for: arguments, ephemeral: ephemeral)?.next()
        // Waiters resume only after the action ran, so a test woken by the call observes its effects.
        // They stay registered meanwhile, so a timeout or cancellation still reaches them.
        resumeInvocationWaiters()
        return outcome
    }

    private func markVerified(_ sequences: [UInt64]) {
        state.withLock { $0.log.markVerified(sequences) }
    }

    /// Assigning the sequence under the member lock keeps `log.sequences` sorted. An instance method
    /// rather than a `State` method, because calling a method of the generic `State` looks up its
    /// metadata on every invocation.
    private func recordInvocation(_ arguments: Arguments, in state: inout State) {
        let sequence = nextMockInvocationSequence()
        state.log.sequences.append(sequence)
        state.invocationArguments.append(arguments)
        state.invocationGeneration &+= 1
    }

    private func resumeInvocationWaiters() {
        let waiters = state.withLock { drainInvocationWaiters(in: &$0) }
        waiters.forEach { $0.resume() }
    }

    private func drainInvocationWaiters(in state: inout State) -> [CheckedContinuation<Void, any Error>] {
        // Called on every invocation; skip the generic collection work when nobody waits.
        guard !state.invocationWaiters.isEmpty else {
            return []
        }
        let continuations = Array(state.invocationWaiters.values)
        state.invocationWaiters.removeAll()
        return continuations
    }

    private func waitForInvocationChange(after generation: UInt64) async throws {
        let id = state.withLock { state in
            state.nextWaiterID &+= 1
            return state.nextWaiterID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let immediate: Result<Void, any Error>? = state.withLock { state in
                    // Cancellation is flagged before `onCancel` runs, and both sides check under the
                    // lock, so a cancelled waiter is either never registered or removed by `onCancel`.
                    if Task.isCancelled {
                        return .failure(CancellationError())
                    }
                    guard state.invocationGeneration == generation else {
                        return .success(())
                    }
                    state.invocationWaiters[id] = continuation
                    return nil
                }
                switch immediate {
                    case .success?: continuation.resume()
                    case let .failure(error)?: continuation.resume(throwing: error)
                    case nil: break
                }
            }
        } onCancel: {
            let continuation = state.withLock { $0.invocationWaiters.removeValue(forKey: id) }
            continuation?.resume(throwing: CancellationError())
        }
    }
}

extension [UInt64] {
    /// The index of `value` in this ascending array, found by binary search.
    func sortedIndex(of value: UInt64) -> Int? {
        var low = startIndex
        var high = endIndex
        while low < high {
            let middle = low + (high - low) / 2
            if self[middle] < value {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < endIndex && self[low] == value ? low : nil
    }
}
