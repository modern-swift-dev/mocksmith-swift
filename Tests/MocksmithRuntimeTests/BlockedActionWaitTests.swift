import Dispatch
import Foundation
import Mocksmith
import Synchronization
import Testing

/// Holds an action until `release()`, or for five seconds so a failing test ends instead of hanging.
private final class ActionGate: Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let entered = Atomic(false)
    private let left = Atomic(false)

    var isBlocking: Bool {
        entered.load(ordering: .sequentiallyConsistent) && !left.load(ordering: .sequentiallyConsistent)
    }

    func block() {
        entered.store(true, ordering: .sequentiallyConsistent)
        _ = semaphore.wait(timeout: .now() + 5)
        left.store(true, ordering: .sequentiallyConsistent)
    }

    func release() {
        semaphore.signal()
    }
}

/// A member whose action blocks on `gate` when called with 1 and returns at once for other values.
private func gatedMember(_ gate: ActionGate) -> MockMember<Int, Void, Void> {
    let member = MockMember<Int, Void, Void>(name: "save(_:)")
    member.addAction(matching: { _ in true }, outcomes: [.returning(())], action: { _ in })
    member.addAction(matching: { $0 == 1 }, specificity: 1, outcomes: [.returning(())], action: { _ in gate.block() })
    return member
}

private func callOnThread(_ member: MockMember<Int, Void, Void>, _ value: Int) {
    Thread.detachNewThread { try? member.invoke(value) }
}

/// Starts a wait and gives it time to suspend before any call is made.
private func suspendedWait(_ member: MockMember<Int, Void, Void>, count: Int, timeout: Duration) async throws -> Task<Void, any Error> {
    let history = member.callHistory { _ in true }
    let waiting = Task { try await history.waitForCount(count, timeout: timeout) }
    try await Task.sleep(for: .milliseconds(100))
    return waiting
}

private func waitUntilBlocking(_ gate: ActionGate) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while !gate.isBlocking, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(1))
    }
    try #require(gate.isBlocking)
}

@Test func `call history wait returns by its timeout while an action is blocked`() async throws {
    let gate = ActionGate()
    let member = gatedMember(gate)
    let waiting = try await suspendedWait(member, count: 1, timeout: .milliseconds(500))
    callOnThread(member, 1)

    // The call was recorded, so the wait succeeds once it stops waiting for the action.
    try await waiting.value
    #expect(gate.isBlocking)
    gate.release()
}

@Test func `call history wait times out for missing calls while an action is blocked`() async throws {
    let gate = ActionGate()
    let member = gatedMember(gate)
    let waiting = try await suspendedWait(member, count: 2, timeout: .milliseconds(500))
    callOnThread(member, 1)

    await #expect(throws: MockWaitError.timedOut(member: "save(_:)", expectedCount: 2, actualCount: 1)) {
        try await waiting.value
    }
    #expect(gate.isBlocking)
    gate.release()
}

@Test func `cancelled call history wait returns while an action is blocked`() async throws {
    let gate = ActionGate()
    let member = gatedMember(gate)
    let waiting = try await suspendedWait(member, count: 1, timeout: .seconds(60))
    callOnThread(member, 1)
    try await waitUntilBlocking(gate)

    waiting.cancel()
    await #expect(throws: CancellationError.self) { try await waiting.value }
    #expect(gate.isBlocking)
    gate.release()
}

@Test func `second call wakes a wait for two calls while the first action is blocked`() async throws {
    let gate = ActionGate()
    let member = gatedMember(gate)
    let waiting = try await suspendedWait(member, count: 2, timeout: .seconds(60))
    callOnThread(member, 1)
    try await waitUntilBlocking(gate)
    callOnThread(member, 2)

    try await waiting.value
    #expect(gate.isBlocking)
    gate.release()
}
