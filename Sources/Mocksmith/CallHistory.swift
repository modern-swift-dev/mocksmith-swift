import Foundation

/// Errors thrown while waiting for recorded mock calls.
public enum MockWaitError: Error, Sendable, Equatable, CustomStringConvertible {
    /// Fewer than `expectedCount` matching calls to `member` were recorded before the timeout.
    /// `actualCount` is the number recorded by then.
    case timedOut(member: String, expectedCount: Int, actualCount: Int)

    /// A sentence naming the member and the expected and received call counts.
    public var description: String {
        switch self {
            case let .timedOut(member, expectedCount, actualCount):
                "Timed out waiting for \(expectedCount) call(s) to \(member); received \(actualCount)."
        }
    }
}

/// Errors thrown while reading a call history with an invalid cardinality.
public enum CallHistoryError: Error, Sendable, Equatable, CustomStringConvertible {
    /// ``CallHistory/onlyArgument`` found no matching call, or more than one. `actualCount` is the
    /// number of matching calls.
    case expectedExactlyOne(member: String, actualCount: Int)
    /// A matching call to `member` was required, but none was recorded. The test adapters'
    /// `requireLastArgument` reports its description.
    case expectedAtLeastOne(member: String)

    /// A sentence naming the member and the number of matching calls that was expected.
    public var description: String {
        switch self {
            case let .expectedExactlyOne(member, actualCount):
                "Expected exactly one matching call to \(member); received \(actualCount)."
            case let .expectedAtLeastOne(member):
                "Expected at least one matching call to \(member)."
        }
    }
}

/// The failure message the test-runner adapters report for an error thrown by a call-history wait or
/// requirement.
package func mocksmithAdapterMessage(for error: any Error) -> String {
    switch error {
        case let error as MockWaitError: error.description
        case let error as CallHistoryError: error.description
        case is CancellationError: "Waiting for mock calls was cancelled."
        default: "Waiting for mock calls failed: \(error)."
    }
}

/// The recorded arguments of one channel at one point in time.
struct CallHistorySnapshot<Arguments> {
    /// Changes whenever an invocation is recorded or invocations are reset.
    let generation: UInt64
    /// Changes whenever invocations are reset; between resets `arguments` only grows.
    let resets: UInt64
    /// Every recorded argument in invocation order, before matching.
    let arguments: [Arguments]
}

/// A typed, observational view of invocations recorded by one mock member.
///
/// Sendable under the mock contract: mocks are test doubles, so user-supplied values, matchers, actions,
/// and answers are assumed safe to use from any thread that calls the mock.
public struct CallHistory<Arguments>: Sendable {
    private enum WaitResult: Sendable {
        case changed
        case timedOut
    }

    private let member: String
    private let snapshot: @Sendable () -> CallHistorySnapshot<Arguments>
    // Sound: like every mock matcher, this one may run on whichever thread uses the mock; the mock's
    // documented contract leaves its thread safety to the test that supplies it.
    private nonisolated(unsafe) let matching: (Arguments) -> Bool
    private let waitForChange: @Sendable (UInt64) async throws -> Void

    package var _mocksmithMemberName: String {
        member
    }

    init(
        member: String,
        snapshot: @escaping @Sendable () -> CallHistorySnapshot<Arguments>,
        matching: @escaping (Arguments) -> Bool,
        waitForChange: @escaping @Sendable (UInt64) async throws -> Void
    ) {
        self.member = member
        self.snapshot = snapshot
        self.matching = matching
        self.waitForChange = waitForChange
    }

    /// The matching arguments in invocation order.
    public var arguments: [Arguments] {
        snapshot().arguments.filter(matching)
    }

    /// The number of matching invocations.
    public var count: Int {
        matchingCount(in: snapshot().arguments[...])
    }

    /// The first matching argument, if a call was recorded.
    public var firstArgument: Arguments? {
        snapshot().arguments.first(where: matching)
    }

    /// The last matching argument, if a call was recorded.
    public var lastArgument: Arguments? {
        snapshot().arguments.last(where: matching)
    }

    /// The matching argument at `index`, or `nil` when the index is out of bounds.
    public func argument(at index: Int) -> Arguments? {
        guard index >= 0 else {
            return nil
        }
        var remaining = index
        for argument in snapshot().arguments where matching(argument) {
            if remaining == 0 {
                return argument
            }
            remaining -= 1
        }
        return nil
    }

    /// The sole matching argument, or an error unless exactly one call was recorded.
    public var onlyArgument: Arguments {
        get throws {
            let arguments = snapshot().arguments
            guard let first = arguments.firstIndex(where: matching) else {
                throw CallHistoryError.expectedExactlyOne(member: member, actualCount: 0)
            }
            let rest = arguments[(first + 1)...]
            guard !rest.contains(where: matching) else {
                throw CallHistoryError.expectedExactlyOne(member: member, actualCount: 1 + matchingCount(in: rest))
            }
            return arguments[first]
        }
    }

    /// Waits until at least `count` matching calls have been recorded.
    ///
    /// It returns by `timeout`, and at once when its task is cancelled, even while an action of the mock
    /// is still running. The wait covers the recording of the calls, not what happens afterwards:
    ///
    /// - A call is recorded before its action runs. A wait that is already suspended normally resumes
    ///   after the action, but one that starts after the call was recorded, reaches its timeout, or is
    ///   woken by another call to the same member can return before the action has finished.
    /// - A call that `willSuspend` holds is recorded just before it can be resumed, so
    ///   ``PendingCall/resume(returning:)`` can still return `false`. Wait for suspended calls with
    ///   ``PendingCall/waitUntilCalled(count:timeout:)`` instead.
    ///
    /// - Throws: ``MockWaitError/timedOut(member:expectedCount:actualCount:)`` when fewer calls were
    ///   recorded in time, or `CancellationError`.
    public func waitForCount(_ count: Int, timeout: Duration) async throws {
        precondition(count >= 0, "Call-history count must not be negative")
        guard count > 0 else {
            return
        }

        // Each recorded argument is matched once; later checks only look at newer invocations.
        var progress = WaitProgress()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            try Task.checkCancellation()
            let generation = progress.update(with: snapshot(), matching: matching)
            if progress.matched >= count {
                return
            }
            if clock.now >= deadline {
                throw MockWaitError.timedOut(member: member, expectedCount: count, actualCount: progress.matched)
            }

            let result = try await waitForChange(
                after: generation,
                until: deadline,
                clock: clock
            )
            if result == .timedOut {
                progress.update(with: snapshot(), matching: matching)
                if progress.matched >= count {
                    return
                }
                throw MockWaitError.timedOut(member: member, expectedCount: count, actualCount: progress.matched)
            }
        }
    }

    private func matchingCount(in arguments: ArraySlice<Arguments>) -> Int {
        var count = 0
        for argument in arguments where matching(argument) {
            count += 1
        }
        return count
    }

    private func waitForChange(
        after generation: UInt64,
        until deadline: ContinuousClock.Instant,
        clock: ContinuousClock
    ) async throws -> WaitResult {
        try await withThrowingTaskGroup(of: WaitResult.self) { group in
            group.addTask {
                try await waitForChange(generation)
                return .changed
            }
            group.addTask {
                try await clock.sleep(until: deadline)
                return .timedOut
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else {
                preconditionFailure("Wait task group unexpectedly completed without a result")
            }
            return result
        }
    }
}

/// Matching progress over append-only invocations, restarted when invocations are reset.
private struct WaitProgress {
    private(set) var matched = 0
    private var scanned = 0
    private var resets: UInt64?

    /// Matches arguments recorded since the last update and returns the snapshot's generation.
    @discardableResult mutating func update<Arguments>(
        with snapshot: CallHistorySnapshot<Arguments>,
        matching: (Arguments) -> Bool
    ) -> UInt64 {
        if snapshot.resets != resets {
            resets = snapshot.resets
            matched = 0
            scanned = 0
        }
        for argument in snapshot.arguments[scanned...] where matching(argument) {
            matched += 1
        }
        scanned = snapshot.arguments.count
        return snapshot.generation
    }
}
