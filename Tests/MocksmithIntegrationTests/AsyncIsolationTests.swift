import Mocksmith
import MocksmithTesting
import Testing

private struct AsyncIsolationError: Error {}

private struct AsyncIsolationToken: ~Copyable {
    let raw: Int
}

@MainActor @Mockable(.macro) private protocol MainActorAsyncService {
    var current: Int { get async }
    subscript(_ index: Int) -> Int { get async }
    func load(_ value: Int) async -> Int
    func save(_ value: Int) async throws
    @MockNoncopyable func redeem(_ token: borrowing AsyncIsolationToken) async -> Int
}

@globalActor private actor AsyncIsolationActor {
    static let shared = AsyncIsolationActor()
}

@AsyncIsolationActor @Mockable(.macro) private protocol GlobalActorAsyncService {
    var current: Int { get async throws }
    subscript(_ index: Int) -> Int { get async throws }
    func load(_ value: Int) async -> Int
    @MockNoncopyable func redeem(_ token: borrowing AsyncIsolationToken) async throws -> Int
}

@Mockable(.macro) private protocol ActorAsyncService: Actor {
    var current: Int { get async }
    subscript(_ index: Int) -> Int { get async }
    func load(_ value: Int) async throws -> Int
    @MockNoncopyable func redeem(_ token: borrowing AsyncIsolationToken) async -> Int
}

@Test @MainActor private func `main actor async members match and act on the main actor`() async throws {
    let mock = MainActorAsyncServiceMock()
    var acted: [String] = []
    func act(_ member: String) {
        MainActor.preconditionIsolated()
        acted.append(member)
    }
    Given(mock).current.willReturn(1)
    Given(mock).subscriptGet(.any).willReturn(1)
    Given(mock).load(.any).willReturn(1)
    Given(mock).redeem(.any).willProduce { 1 }
    Perform(mock).current { act("current") }
    Perform(mock).subscriptGet(.any) { _ in act("subscript") }
    Perform(mock).load(.matching { _ in MainActor.preconditionIsolated(); return true }) { _ in act("load") }
    Perform(mock).save(.any) { _ in act("save") }
    Perform(mock).redeem(.any) { _ in act("redeem") }

    _ = await mock.current
    _ = await mock[1]
    _ = await mock.load(1)
    try await mock.save(1)
    _ = await mock.redeem(AsyncIsolationToken(raw: 1))

    #expect(acted == ["current", "subscript", "load", "save", "redeem"])
}

@Test @AsyncIsolationActor private func `custom global actor async members match and act on their actor`() async throws {
    let mock = GlobalActorAsyncServiceMock()
    var acted: [String] = []
    func act(_ member: String) {
        AsyncIsolationActor.shared.preconditionIsolated()
        acted.append(member)
    }
    Given(mock).current.willReturn(1)
    Given(mock).subscriptGet(.any).willReturn(1)
    Given(mock).load(.any).willReturn(1)
    Given(mock).redeem(.any).willProduce { 1 }
    Perform(mock).current { act("current") }
    Perform(mock).subscriptGet(.any) { _ in act("subscript") }
    Perform(mock).load(.matching { _ in AsyncIsolationActor.shared.preconditionIsolated(); return true }) { _ in act("load") }
    Perform(mock).redeem(.any) { _ in act("redeem") }

    _ = try await mock.current
    _ = try await mock[1]
    _ = await mock.load(1)
    _ = try await mock.redeem(AsyncIsolationToken(raw: 1))

    #expect(acted == ["current", "subscript", "load", "redeem"])
}

@Test private func `actor mock async members match and act on the mock`() async throws {
    let mock = ActorAsyncServiceMock()
    Given(mock).current.willReturn(1)
    Given(mock).subscriptGet(.any).willReturn(1)
    Given(mock).load(.any).willReturn(1)
    Given(mock).redeem(.any).willProduce { 1 }
    try await confirmation(expectedCount: 4) { acted in
        Perform(mock).current { mock.preconditionIsolated(); acted() }
        Perform(mock).subscriptGet(.any) { _ in mock.preconditionIsolated(); acted() }
        Perform(mock).load(.matching { _ in mock.preconditionIsolated(); return true }) { _ in mock.preconditionIsolated(); acted() }
        Perform(mock).redeem(.any) { _ in mock.preconditionIsolated(); acted() }

        _ = await mock.current
        _ = await mock[1]
        _ = try await mock.load(1)
        _ = await mock.redeem(AsyncIsolationToken(raw: 1))
    }
}

@Test @MainActor private func `calls started in order from the main actor are recorded in order`() async {
    for _ in 0 ..< 500 {
        let mock = MainActorAsyncServiceMock()
        Given(mock).load(.any).willReturn(1)
        let tasks = (0 ..< 4).map { index in Task { _ = await mock.load(index) } }
        for task in tasks {
            await task.value
        }
        guard Calls(mock).load(.any).arguments == [0, 1, 2, 3] else {
            Issue.record("recorded \(Calls(mock).load(.any).arguments)")
            return
        }
    }
}

@Test @MainActor private func `suspended calls are queued in call order`() async throws {
    for _ in 0 ..< 500 {
        let mock = MainActorAsyncServiceMock()
        let control = Given(mock).load(.any).willSuspend().control
        let tasks = (0 ..< 4).map { index in Task { await mock.load(index) } }
        try await control.waitUntilCalled(count: 4, timeout: .seconds(20))
        let queued = control.arguments
        for value in 0 ..< 4 {
            control.resume(returning: value * 10)
        }
        var results: [Int] = []
        for task in tasks {
            await results.append(task.value)
        }
        guard queued == [0, 1, 2, 3], results == [0, 10, 20, 30] else {
            Issue.record("queued \(queued), resumed \(results)")
            return
        }
    }
}

// MARK: - Arguments that aren't Sendable

private final class AsyncIsolationDraft {
    var text = ""
}

@MainActor @Mockable(.macro) private protocol MainActorDraftService {
    subscript(_ draft: AsyncIsolationDraft) -> Int { get async throws }
    func save(_ draft: AsyncIsolationDraft) async -> Int
    func send(_ options: [String: Any], completion: @escaping () -> Void) async throws
    func visit(_ value: Int, body: (Int) -> Void) async throws -> Int
    func encode(_ value: some Encodable) async -> Int
    @MockNoncopyable func redeem(_ token: consuming AsyncIsolationToken, into draft: AsyncIsolationDraft) async -> Int
}

@Mockable(.macro) private protocol ActorDraftService: Actor {
    func save(_ draft: AsyncIsolationDraft) async -> Int
    @MockNoncopyable func redeem(_ token: consuming AsyncIsolationToken) async -> Int
}

@Mockable(.macro) private protocol MixedIsolationDraftService {
    @MainActor func save(_ draft: AsyncIsolationDraft) async -> Int
    nonisolated(nonsending) func copy(_ draft: AsyncIsolationDraft) async -> AsyncIsolationDraft
}

@Test @MainActor private func `main actor async members accept arguments that are not Sendable`() async throws {
    let mock = MainActorDraftServiceMock()
    let draft = AsyncIsolationDraft()
    draft.text = "draft"
    Given(mock).subscriptGet(.sameInstance(draft)).willReturn(1)
    Given(mock).save(.any).willAnswer { $0.text.count }
    Given(mock).visit(.any).willReturn(2)
    Given(mock).encode(.value("a")).willReturn(3)
    Given(mock).redeem(.any, into: .any).willAnswer { token, draft in token.raw + draft.text.count }
    var completed = false
    Perform(mock).send(.any, completion: .any) { _, completion in completion() }
    var visited: [Int] = []
    Perform(mock).visit(.any) { value, body in body(value) }

    #expect(try await mock[draft] == 1)
    #expect(await mock.save(draft) == 5)
    try await mock.send(["key": draft]) { completed = true }
    #expect(completed)
    #expect(try await mock.visit(7) { visited.append($0) } == 2)
    #expect(visited == [7])
    #expect(await mock.encode("a") == 3)
    #expect(await mock.redeem(AsyncIsolationToken(raw: 2), into: draft) == 7)
}

@Test @MainActor private func `async members with their own isolation accept arguments that are not Sendable`() async {
    let mock = MixedIsolationDraftServiceMock()
    let draft = AsyncIsolationDraft()
    Given(mock).save(.any).willReturn(1)
    Given(mock).copy(.any).willAnswer { $0 }
    var acted = false
    Perform(mock).copy(.any) { _ in
        MainActor.preconditionIsolated()
        acted = true
    }

    #expect(await mock.save(draft) == 1)
    #expect(await mock.copy(draft) === draft)
    #expect(acted)
}

@Test private func `actor async members accept arguments that are not Sendable`() async {
    let mock = ActorDraftServiceMock()
    Given(mock).save(.any).willAnswer { $0.text.count }
    Given(mock).redeem(.any).willProduce { 4 }

    #expect(await mock.save(AsyncIsolationDraft()) == 0)
    #expect(await mock.redeem(AsyncIsolationToken(raw: 1)) == 4)
}
