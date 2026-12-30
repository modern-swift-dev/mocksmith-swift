import Mocksmith
import MocksmithTesting
import Testing

struct OrderExpect: Equatable { var value = 0 }
struct StaticCalls: Equatable { var value = 0 }
typealias ExpectedOrder = OrderExpect

enum Library {
    protocol Verify {}
    struct Calls: Equatable, Verify { var value = 0 }
}

@Mockable protocol HiddenTypePlugin {
    associatedtype Element: Library.Verify
    func nested(_ calls: Library.Calls) -> Element
    func qualified(_ order: MocksmithNameClashTests.OrderExpect) -> MocksmithNameClashTests::OrderExpect
    func aliased(_ order: ExpectedOrder)
    func generic<Calls>(_ calls: Calls) -> Calls
    func instance(_ calls: StaticCalls)
}

@Mockable(.macro) private protocol HiddenTypeMacro {
    associatedtype Element: Library.Verify
    func nested(_ calls: Library.Calls) -> Element
    func qualified(_ order: MocksmithNameClashTests.OrderExpect) -> MocksmithNameClashTests::OrderExpect
    func aliased(_ order: ExpectedOrder)
    func generic<Calls>(_ calls: Calls) -> Calls
    func instance(_ calls: StaticCalls)
}

@Test private func `a type named like one that the mock declares can be qualified or aliased`() {
    let plugin = HiddenTypePluginMock<Library.Calls>()
    Given(plugin).nested(.any).willReturn(Library.Calls(value: 1))
    Given(plugin).qualified(.any).willReturn(OrderExpect(value: 2))
    Given(plugin).aliased(.any)
    Given(plugin).generic(.value(3)).willReturn(4)
    Given(plugin).instance(.any)
    #expect(plugin.nested(Library.Calls()) == Library.Calls(value: 1))
    #expect(plugin.qualified(OrderExpect()) == OrderExpect(value: 2))
    #expect(plugin.generic(3) == 4)
    plugin.aliased(OrderExpect(value: 5))
    plugin.instance(StaticCalls(value: 6))
    Verify(plugin, 1).aliased(.value(OrderExpect(value: 5)))
    Verify(plugin, 1).instance(.value(StaticCalls(value: 6)))

    let macro = HiddenTypeMacroMock<Library.Calls>()
    Given(macro).nested(.any).willReturn(Library.Calls(value: 1))
    Given(macro).qualified(.any).willReturn(OrderExpect(value: 2))
    Given(macro).generic(.value(3)).willReturn(4)
    #expect(macro.nested(Library.Calls()) == Library.Calls(value: 1))
    #expect(macro.qualified(OrderExpect()) == OrderExpect(value: 2))
    #expect(macro.generic(3) == 4)
}

/// The names of the protocols themselves; `Static` generates a mock named `StaticMock`.
private enum ProtocolScope {
    @Mockable(.macro) protocol Mock { var value: Int { get } }
    @Mockable(.macro) protocol Count { var value: Int { get } }
    @Mockable(.macro) protocol Calls { var value: Int { get } }
    @Mockable(.macro) protocol Static { static var value: Int { get } }
}

@Test(.isolatedStaticMocks) private func `a protocol can have the name of a runtime type`() {
    let mock = ProtocolScope.MockMock()
    let count = ProtocolScope.CountMock()
    let calls = ProtocolScope.CallsMock()
    Given(mock).value.willReturn(1)
    Given(count).value.willReturn(2)
    Given(calls).value.willReturn(3)
    Given(ProtocolScope.StaticMock.self).value.willReturn(4)
    #expect(mock.value == 1)
    #expect(count.value == 2)
    #expect(calls.value == 3)
    #expect(ProtocolScope.StaticMock.value == 4)
}
