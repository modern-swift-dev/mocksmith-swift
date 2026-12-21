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

// MARK: - Subscript without index parameters

@Mockable
protocol ParameterlessSubscriptPlugin {
    subscript() -> Int { get set }
}

@Mockable(.macro)
private protocol ParameterlessSubscriptMacro {
    subscript() -> Int { get set }
}

@Test private func parameterlessSubscriptIsStubbedAndVerified() {
    let plugin = ParameterlessSubscriptPluginMock()
    Given(plugin).subscriptGet().willReturn(1)
    Given(plugin).subscriptSet(value: .any)
    #expect(plugin[] == 1)
    plugin[] = 2
    Verify(plugin, 1).subscriptGet()
    Verify(plugin, 1).subscriptSet(value: .value(2))

    let macro = ParameterlessSubscriptMacroMock()
    var received: [Int] = []
    Given(macro).subscriptGet().willReturn(3)
    Perform(macro).subscriptSet(value: .any) { received.append($0) }
    #expect(macro[] == 3)
    macro[] = 4
    #expect(received == [4])
    #expect(Calls(macro).subscriptSet(value: .any).lastArgument == 4)
    Verify(macro, 1).subscriptSet(value: .value(4))
}
