import Mocksmith
import MocksmithTesting
import Testing

// Each edge case is declared twice so that both generation modes compile it:
// the build plugin (`@Mockable`) and the compiler macro (`@Mockable(.macro)`).

// MARK: - Members named like generated DSL storage

@Mockable
protocol DSLStorageNamesPlugin {
    var count: Int { get }
    func report()
    func mock() -> Int
    func order(_ id: Int)
}

@Mockable(.macro)
private protocol DSLStorageNamesMacro {
    var count: Int { get }
    func report()
    func mock() -> Int
    func order(_ id: Int)
}

@Test private func membersNamedLikeDSLStorageAreStubbedAndVerified() {
    let plugin = DSLStorageNamesPluginMock()
    Given(plugin).count.willReturn(3)
    Given(plugin).mock().willReturn(4)
    Given(plugin).report()
    Given(plugin).order(.any)
    #expect(plugin.count == 3)
    #expect(plugin.mock() == 4)
    plugin.report()
    plugin.order(1)
    Verify(plugin, 1).count()
    Verify(plugin, 1).report()
    Verify(plugin, 1).order(.value(1))

    let macro = DSLStorageNamesMacroMock()
    Given(macro).count.willReturn(5)
    Given(macro).mock().willReturn(6)
    #expect(macro.count == 5)
    #expect(macro.mock() == 6)
    Verify(macro, 1).count()
    Verify(macro, 1).mock()
}
