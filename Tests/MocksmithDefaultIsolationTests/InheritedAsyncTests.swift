import ExternalAsyncProtocols
import Foundation
import Mocksmith
import MocksmithTesting
import Testing

final class AsyncDraft {
    var text = "draft"
}

actor AsyncDraftActor {}

/// The generator can't see that this target isolates these requirements to the main actor.
protocol AsyncParent {
    init(draft: AsyncDraft) async
    static func shared(_ draft: AsyncDraft) async -> Int
    var current: AsyncDraft { get async }
    subscript(_ draft: AsyncDraft) -> Int { get async throws }
    func load(_ value: Int) async -> Int
    func save(_ draft: AsyncDraft) async throws
    func isolated(_ value: Int, to actor: isolated AsyncDraftActor) async -> Int
}

@Mockable @MainActor protocol AsyncChild: AsyncParent {}
@Mockable @MainActor protocol ExternalAsyncChild: ExternalAsyncStore {}
@Mockable protocol DefaultExternalAsyncChild: ExternalAsyncStore {
    func own(_ draft: AsyncDraft) async -> Int
}

@Mockable(.macro) @MainActor protocol MacroAsyncService {
    nonisolated func load(_ draft: AsyncDraft) async -> Int
    nonisolated var current: AsyncDraft { get async }
    @concurrent nonisolated func compute(_ value: Int) async -> Int
}

private nonisolated func isOffMainThread(_ value: Int) -> Bool {
    !Thread.isMainThread
}

struct InheritedAsyncTests {
    @Test(.isolatedStaticMocks) func `inherited async requirements act on the main actor`() async throws {
        let draft = AsyncDraft()
        let mock = await AsyncChildMock(draft: draft)
        var acted: [String] = []
        func act(_ member: String) {
            MainActor.preconditionIsolated()
            acted.append(member)
        }
        Given(AsyncChildMock.self).shared(.any).willReturn(1)
        Given(mock).current.willReturn(draft)
        Given(mock).subscriptGet(.sameInstance(draft)).willReturn(2)
        Given(mock).load(.any).willReturn(3)
        Given(mock).isolated(.any, to: .any).willReturn(4)
        Perform(AsyncChildMock.self).shared(.any) { _ in act("shared") }
        Perform(mock).current { act("current") }
        Perform(mock).subscriptGet(.any) { _ in act("subscript") }
        Perform(mock).load(.any) { _ in act("load") }
        Perform(mock).save(.any) { act("save \($0.text)") }

        #expect(await AsyncChildMock.shared(draft) == 1)
        #expect(await mock.current === draft)
        #expect(try await mock[draft] == 2)
        #expect(await mock.load(1) == 3)
        try await mock.save(draft)
        #expect(await mock.isolated(1, to: AsyncDraftActor()) == 4)
        #expect(acted == ["shared", "current", "subscript", "load", "save draft"])
        Verify(mock, 1).initializer(draft: .sameInstance(draft))
    }

    @Test func `inherited async calls are recorded in the order in which they start`() async {
        for _ in 0 ..< 500 {
            let mock = await AsyncChildMock(draft: AsyncDraft())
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

    @Test func `async requirements of another module act on the caller's actor`() async throws {
        let draft = ExternalDraft(text: "external")
        var acted: [String] = []
        let isolated = ExternalAsyncChildMock()
        Given(isolated).current.willReturn(draft)
        Given(isolated).save(.any).willReturn(1)
        Perform(isolated).save(.any) { MainActor.preconditionIsolated(); acted.append($0.text) }
        let store: any ExternalAsyncStore = isolated
        #expect(try await isolated.save(draft) == 1)
        #expect(try await store.save(draft) == 1)
        #expect(await isolated.current === draft)

        let mock = DefaultExternalAsyncChildMock()
        Given(mock).save(.any).willReturn(2)
        Given(mock).own(.any).willReturn(3)
        Perform(mock).save(.any) { MainActor.preconditionIsolated(); acted.append($0.text) }
        Perform(mock).own(.any) { MainActor.preconditionIsolated(); acted.append($0.text) }
        #expect(try await mock.save(draft) == 2)
        #expect(await mock.own(AsyncDraft()) == 3)
        #expect(acted == ["external", "external", "external", "draft"])
    }

    @Test func `nonisolated async requirements act on the caller's actor`() async {
        let draft = AsyncDraft()
        let mock = MacroAsyncServiceMock()
        var acted = false
        Given(mock).load(.any).willReturn(1)
        Given(mock).current.willReturn(draft)
        Given(mock).compute(.matching(isOffMainThread)).willReturn(2)
        Perform(mock).load(.any) { _ in
            MainActor.preconditionIsolated()
            acted = true
        }
        #expect(await mock.load(draft) == 1)
        #expect(await mock.current === draft)
        #expect(await mock.compute(1) == 2)
        #expect(acted)
    }
}
