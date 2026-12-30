import Mocksmith
import MocksmithTesting
import Testing
#if canImport(ObjectiveC)
    import Foundation
#endif

typealias ClosurePropertyHandler = (Int) -> String

@Mockable
protocol ClosurePropertiesPlugin {
    var formatter: (Int) -> String { get }
    var handler: (Int) -> String { get set }
    var aliased: ClosurePropertyHandler { get set }
    var sendable: @Sendable (Int) -> String { get set }
    var isolated: @MainActor (Int) -> String { get }
    var loaded: (Int) -> String { get async }
    static var shared: (Int) -> String { get set }
    @MainActor var bound: (Int) -> String { get set }
}

@Mockable(.macro)
private protocol ClosurePropertiesMacro {
    var formatter: (Int) -> String { get }
    var aliased: ClosurePropertyHandler { get set }
}

@Test private func `closure properties are stubbed and verified`() async {
    let plugin = ClosurePropertiesPluginMock()
    Given(plugin).formatter.willReturn { "formatted \($0)" }
    Given(plugin).handler.willReturn { "handled \($0)" }
    Given(plugin).handler(set: .any)
    Given(plugin).aliased.willReturn { "aliased \($0)" }
    Given(plugin).sendable.willReturn { "sendable \($0)" }
    Given(plugin).isolated.willReturn { "isolated \($0)" }
    Given(plugin).loaded.willReturn { "loaded \($0)" }
    #expect(plugin.formatter(1) == "formatted 1")
    #expect(plugin.handler(2) == "handled 2")
    #expect(plugin.aliased(3) == "aliased 3")
    #expect(plugin.sendable(4) == "sendable 4")
    #expect(await plugin.isolated(5) == "isolated 5")
    #expect(await plugin.loaded(6) == "loaded 6")
    plugin.handler = { "assigned \($0)" }
    Verify(plugin, 1).handler(set: .any)
    #expect(Calls(plugin).handler(set: .any).lastArgument?(7) == "assigned 7")

    let macro = ClosurePropertiesMacroMock()
    Given(macro).formatter.willReturn { "macro \($0)" }
    #expect(macro.formatter(8) == "macro 8")
    Verify(macro, 1).formatter()
}

@Test private func `closure properties are controlled through MockState`() async {
    let plugin = ClosurePropertiesPluginMock()
    let formatter = MockState(plugin).formatter(initial: { "first \($0)" })
    #expect(plugin.formatter(1) == "first 1")
    formatter.value = { "second \($0)" }
    #expect(plugin.formatter(2) == "second 2")

    let handler = MockState(plugin).handler { "trailing \($0)" }
    #expect(plugin.handler(3) == "trailing 3")
    plugin.handler = { "assigned \($0)" }
    #expect(handler.value(4) == "assigned 4")

    let stored: ClosurePropertyHandler = { "stored \($0)" }
    let aliased = MockState(plugin).aliased(initial: stored)
    #expect(plugin.aliased(5) == "stored 5")
    plugin.aliased = { "assigned \($0)" }
    #expect(aliased.value(6) == "assigned 6")

    _ = MockState(plugin).sendable(initial: { "sendable \($0)" })
    _ = MockState(plugin).isolated(initial: { "isolated \($0)" })
    _ = MockState(plugin).loaded(initial: { "loaded \($0)" })
    #expect(plugin.sendable(7) == "sendable 7")
    #expect(await plugin.isolated(8) == "isolated 8")
    #expect(await plugin.loaded(9) == "loaded 9")

    let macro = ClosurePropertiesMacroMock()
    _ = MockState(macro).aliased(initial: { "macro \($0)" })
    #expect(macro.aliased(10) == "macro 10")
}

@Test @MainActor private func `global actor closure properties are controlled through MockState`() {
    let plugin = ClosurePropertiesPluginMock()
    let bound = MockState(plugin).bound(initial: { "bound \($0)" })
    #expect(plugin.bound(1) == "bound 1")
    plugin.bound = { "assigned \($0)" }
    #expect(bound.value(2) == "assigned 2")
}

@Test(.isolatedStaticMocks) private func `static closure properties are controlled through MockState`() {
    let shared = MockState(ClosurePropertiesPluginMock.self).shared(initial: { "shared \($0)" })
    #expect(ClosurePropertiesPluginMock.shared(1) == "shared 1")
    ClosurePropertiesPluginMock.shared = { "assigned \($0)" }
    #expect(shared.value(2) == "assigned 2")
}

#if canImport(ObjectiveC)
    @Mockable(.macro)
    @objc
    private protocol BlockPropertyMacro: NSObjectProtocol {
        var completion: @convention(block) (Int) -> Int { get set }
    }

    @Test private func `block properties are controlled through MockState`() {
        let mock = BlockPropertyMacroMock()
        let completion = MockState(mock).completion(initial: { $0 + 1 })
        #expect(mock.completion(1) == 2)
        mock.completion = { $0 * 10 }
        #expect(completion.value(2) == 20)
        Given(mock).completion.willReturn { $0 - 1 }
        #expect(mock.completion(3) == 2)
    }
#endif

// MARK: - Initial values of every form

@Mockable
protocol InitialValueFormsPlugin {
    var count: Int? { get set }
    var status: String { get throws }
}

private func loadCount() throws -> Int? {
    3
}

private func fetchCount() async -> Int? {
    4
}

@Test private func `initial values may throw, suspend, or be inferred`() async throws {
    let mock = InitialValueFormsPluginMock()
    #expect(MockState(mock).count(initial: nil).value == nil)
    #expect(MockState(mock).count(initial: try loadCount()).value == 3)
    #expect(MockState(mock).count(initial: await fetchCount()).value == 4)
    let status = MockState(mock).status(initial: .success("ready"))
    #expect(try mock.status == "ready")
    status.fail(with: CancellationError())
    #expect(throws: CancellationError.self) { try mock.status }
}
