import Foundation
import Mocksmith
import Testing

private enum PendingFailure: Error, Equatable {
    case cancelled
    case configured
}

private typealias PendingBuilder = _MocksmithAsyncThrowingReturnStub<Int, Void, String, PendingFailure, (Int) async throws -> String>

private func pendingBuilder(_ member: MockMember<Int, Void, String>) -> PendingBuilder {
    PendingBuilder(
        member: "fetch(_:)",
        apply: { member.addStub(matching: { _ in true }, outcomes: $0) },
        answer: { answer in .answering(answer) }
    )
}

@Test func `pending calls resume in FIFO order and retain arguments`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let pending = pendingBuilder(member).willSuspend()
    let first = Task { try await member.invokeAsync(1) }
    try await pending.control.waitUntilCalled(timeout: .seconds(1))
    let second = Task { try await member.invokeAsync(2) }

    try await pending.control.waitUntilCalled(count: 2, timeout: .seconds(1))
    #expect(pending.control.callCount == 2)
    #expect(pending.control.arguments == [1, 2])

    pending.control.resume(returning: "first")
    pending.control.resume(returning: "second")
    #expect(try await first.value == "first")
    #expect(try await second.value == "second")
}

@Test func `pending control can be stored without the fluent sequence type`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let control: PendingCall<Int, String, PendingFailure> = pendingBuilder(member).willSuspend().control
    let task = Task { try await member.invokeAsync(42) }

    try await control.waitUntilCalled(timeout: .seconds(1))
    #expect(control.callCount == 1)
    #expect(control.arguments == [42])
    control.resume(with: .success("stored"))
    #expect(try await task.value == "stored")
}

@Test func `pending control resumes failures from results`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let control = pendingBuilder(member).willSuspend().control
    let task = Task { try await member.invokeAsync(1) }

    try await control.waitUntilCalled(timeout: .seconds(1))
    control.resume(with: .failure(.configured))
    await #expect(throws: PendingFailure.configured) { try await task.value }
}

@Test func `waiting until called always observes a resumable invocation`() async throws {
    for iteration in 0 ..< 100 {
        let member = MockMember<Int, Void, Int>(name: "iteration")
        let builder = _MocksmithAsyncReturnStub<Int, Void, Int, (Int) async -> Int>(
            member: "iteration",
            apply: { member.addStub(matching: { _ in true }, outcomes: $0) },
            answer: { answer in .answering(answer) }
        )
        let pending = builder.willSuspend()
        let task = Task { try await member.invokeAsync(iteration) }
        try await pending.control.waitUntilCalled(timeout: .seconds(1))
        pending.control.resume(returning: iteration)
        #expect(try await task.value == iteration)
    }
}

@Test func `pending outcome repeats and selected calls survive reset`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let pending = pendingBuilder(member).willSuspend()
    let first = Task { try await member.invokeAsync(1) }
    try await pending.control.waitUntilCalled(timeout: .seconds(1))
    member.reset([.stubs])
    pending.control.resume(returning: "selected")
    #expect(try await first.value == "selected")
    await #expect(throws: MockError.self) { try await member.invokeAsync(2) }

    let repeated = pendingBuilder(member).willSuspend()
    let second = Task { try await member.invokeAsync(2) }
    try await repeated.control.waitUntilCalled(timeout: .seconds(1))
    let third = Task { try await member.invokeAsync(3) }
    try await repeated.control.waitUntilCalled(count: 2, timeout: .seconds(1))
    repeated.control.resume(returning: "two")
    repeated.control.resume(returning: "three")
    #expect(try await second.value == "two")
    #expect(try await third.value == "three")
}

@Test func `pending sequence mixes answers failures and distinct suspensions`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let first = pendingBuilder(member).willSuspend()
    let second = first
        .thenReturn("fixed")
        .thenThrow(.configured)
        .thenAnswer { "answer-\($0)" }
        .thenSuspend()

    let one = Task { try await member.invokeAsync(1) }
    try await first.control.waitUntilCalled(timeout: .seconds(1))
    first.control.resume(returning: "pending")
    #expect(try await one.value == "pending")
    #expect(try await member.invokeAsync(2) == "fixed")
    await #expect(throws: PendingFailure.configured) { try await member.invokeAsync(3) }
    #expect(try await member.invokeAsync(4) == "answer-4")

    let five = Task { try await member.invokeAsync(5) }
    try await second.control.waitUntilCalled(timeout: .seconds(1))
    #expect(first.control.callCount == 1)
    #expect(second.control.arguments == [5])
    second.control.resume(returning: "second pending")
    #expect(try await five.value == "second pending")
}

@Test func `cancellation can be ignored or mapped to failure`() async throws {
    let ignoredMember = MockMember<Int, Void, String>(name: "ignored")
    let ignored = pendingBuilder(ignoredMember).willSuspend()
    let ignoredTask = Task { try await ignoredMember.invokeAsync(1) }
    try await ignored.control.waitUntilCalled(timeout: .seconds(1))
    ignoredTask.cancel()
    ignored.control.resume(returning: "still pending")
    #expect(try await ignoredTask.value == "still pending")

    let failedMember = MockMember<Int, Void, String>(name: "failed")
    let failed = pendingBuilder(failedMember).willSuspend(cancellation: .fail(with: .cancelled))
    let failedTask = Task { try await failedMember.invokeAsync(2) }
    try await failed.control.waitUntilCalled(timeout: .seconds(1))
    failedTask.cancel()
    await #expect(throws: PendingFailure.cancelled) { try await failedTask.value }
    #expect(failed.control.callCount == 1)
    #expect(failed.control.arguments == [2])
}

@Test func `pending void calls resume and chain success`() async throws {
    let member = MockMember<Void, Void, Void>(name: "refresh")
    let builder = _MocksmithAsyncThrowingReturnStub<Void, Void, Void, PendingFailure, () async throws -> Void>(
        member: "refresh",
        apply: { member.addStub(matching: { _ in true }, outcomes: $0) },
        answer: { answer in .answering { _ in try await answer() } }
    )
    let pending = builder.willSuspend().thenSucceed()
    let first = Task { try await member.invokeAsync(()) }
    try await pending.control.waitUntilCalled(timeout: .seconds(1))
    pending.control.resume()
    try await first.value
    try await member.invokeAsync(())
}

@Test func `async throwing builders resolve result sequences`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let builder = pendingBuilder(member)
    builder.willResolve(.success("first"), .failure(.configured))
        .thenResolve(.success("last"))

    #expect(try await member.invokeAsync(1) == "first")
    await #expect(throws: PendingFailure.configured) { try await member.invokeAsync(2) }
    #expect(try await member.invokeAsync(3) == "last")
    #expect(try await member.invokeAsync(4) == "last")
}

@Test func `throwing void builders resolve result sequences`() throws {
    let member = MockMember<Void, Void, Void>(name: "refresh")
    let builder = _MocksmithThrowingVoidStub<Void, Void, PendingFailure, () throws -> Void>(
        apply: { member.addStub(matching: { _ in true }, outcomes: $0) },
        answer: { answer in .answering { _, _ in try answer() } }
    )
    builder.willResolve(.success(()), .failure(.configured))
        .thenResolve(.success(()))

    try member.invoke(())
    #expect(throws: PendingFailure.configured) { try member.invoke(()) }
    try member.invoke(())
}

@Test func `throwing return builders resolve result sequences`() throws {
    let member = MockMember<Int, Void, Int>(name: "load(_:)")
    let builder = _MocksmithThrowingReturnStub<Int, Void, Int, PendingFailure, (Int) throws -> Int>(
        apply: { member.addStub(matching: { _ in true }, outcomes: $0) },
        answer: { answer in .answering { arguments, _ in try answer(arguments) } }
    )
    builder.willResolve(.success(1)).thenResolve(.failure(.configured), .success(3))

    #expect(try member.invoke(0) == 1)
    #expect(throws: PendingFailure.configured) { try member.invoke(0) }
    #expect(try member.invoke(0) == 3)
}

@Test func `pending sequences append resolved results`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let pending = pendingBuilder(member).willSuspend().thenResolve(.failure(.configured), .success("resolved"))
    let task = Task { try await member.invokeAsync(1) }

    try await pending.control.waitUntilCalled(timeout: .seconds(1))
    pending.control.resume(returning: "suspended")
    #expect(try await task.value == "suspended")
    await #expect(throws: PendingFailure.configured) { try await member.invokeAsync(2) }
    #expect(try await member.invokeAsync(3) == "resolved")
}

@Test func `invocation cancelled before suspending fails but is recorded`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let first = pendingBuilder(member).willSuspend(cancellation: .fail(with: .cancelled))
    let second = first.thenSuspend()
    let task = Task {
        while !Task.isCancelled {
            await Task.yield()
        }
        return try await member.invokeAsync(1)
    }
    task.cancel()

    await #expect(throws: PendingFailure.cancelled) { try await task.value }
    #expect(first.control.arguments == [1])

    let next = Task { try await member.invokeAsync(2) }
    try await second.control.waitUntilCalled(timeout: .seconds(1))
    second.control.resume(returning: "second")
    #expect(try await next.value == "second")
}

@Test func `cancelling wait until called removes the waiter`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let pending = pendingBuilder(member).willSuspend()
    let waiting = Task { try await pending.control.waitUntilCalled(timeout: .seconds(10)) }

    await Task.yield()
    waiting.cancel()
    await #expect(throws: CancellationError.self) { try await waiting.value }

    let task = Task { try await member.invokeAsync(1) }
    try await pending.control.waitUntilCalled(timeout: .seconds(1))
    pending.control.resume(returning: "resumed")
    #expect(try await task.value == "resumed")
}

@Test func `pending handles resume from another task`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let pending = pendingBuilder(member).willSuspend()
    let task = Task { try await member.invokeAsync(1) }

    try await Task.detached {
        try await pending.control.waitUntilCalled(timeout: .seconds(1))
        pending.control.resume(with: .success("detached"))
    }.value
    #expect(try await task.value == "detached")
}

@Test func `resuming an invocation failed by cancellation reports nothing pending`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let control = pendingBuilder(member).willSuspend(cancellation: .fail(with: .cancelled)).control
    let task = Task { try await member.invokeAsync(1) }
    try await control.waitUntilCalled(timeout: .seconds(1))
    #expect(control.pendingCount == 1)

    task.cancel()
    await #expect(throws: PendingFailure.cancelled) { try await task.value }
    #expect(control.callCount == 1)
    #expect(control.pendingCount == 0)
    #expect(!control.resume(returning: "late"))
    #expect(!control.resume(throwing: .configured))
    #expect(!control.resume(with: .success("late")))
}

@Test func `stub registration is sendable across tasks`() async throws {
    let member = MockMember<Int, Void, String>(name: "fetch(_:)")
    let registration = member.addStub(matching: { _ in true }, outcomes: [.returning("first")])
    await Task.detached { registration.append([.returning("second")]) }.value

    #expect(try member.invoke(1) == "first")
    #expect(try member.invoke(2) == "second")
}
