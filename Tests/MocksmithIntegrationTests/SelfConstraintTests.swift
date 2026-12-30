import Mocksmith
import MocksmithTesting
import Testing

// `where Self: P` means the same as inheriting `P`. Marker protocols are declared
// twice so that both generation modes compile them.

@Mockable protocol ClassConstrainedPlugin where Self: AnyObject {
    var value: Int { get set }
}

@Mockable(.macro) private protocol ClassConstrainedMacro where Self: AnyObject {
    var value: Int { get set }
}

@Test private func `where Self AnyObject makes a class mock`() {
    let plugin = ClassConstrainedPluginMock()
    Given(plugin).value(set: .any)
    let pluginReference: any ClassConstrainedPlugin = plugin
    pluginReference.value = 1
    Verify(plugin, 1).value(set: .value(1))

    let macro = ClassConstrainedMacroMock()
    Given(macro).value(set: .any)
    let macroReference: any ClassConstrainedMacro = macro
    macroReference.value = 2
    Verify(macro, 1).value(set: .value(2))
}

@Mockable protocol SendableConstrainedPlugin where Self: Sendable {
    associatedtype Item where Item: Sendable
    func value() -> Item
}

@Mockable(.macro) private protocol SendableConstrainedMacro where Self: Sendable {
    associatedtype Item where Item: Sendable
    func value() -> Item
}

@Test private func `where Self Sendable makes a sendable mock`() async {
    let plugin = SendableConstrainedPluginMock<Int>()
    Given(plugin).value().willReturn(1)
    #expect(await Task.detached { plugin.value() }.value == 1)

    let macro = SendableConstrainedMacroMock<Int>()
    Given(macro).value().willReturn(2)
    #expect(await Task.detached { macro.value() }.value == 2)
}

@Mockable protocol ActorConstrainedPlugin where Self: Actor {
    func value() -> Int
}

@Mockable(.macro) private protocol ActorConstrainedMacro where Self: Actor {
    func value() -> Int
}

@Test private func `where Self Actor makes an actor mock`() async {
    let plugin = ActorConstrainedPluginMock()
    Given(plugin).value().willReturn(1)
    #expect(await plugin.value() == 1)

    let macro = ActorConstrainedMacroMock()
    Given(macro).value().willReturn(2)
    #expect(await macro.value() == 2)
}

protocol SelfConstraintParent {
    associatedtype Item
    func parent() -> Item
}

protocol SelfConstraintOther {
    func other() -> Int
}

@Mockable protocol SelfConstraintChild where Self: SelfConstraintParent, Self.Item: Equatable {
    func own() -> Int
}

@Mockable protocol SelfConstraintComposition where Self: SelfConstraintChild & SelfConstraintOther {}

@Test private func `where Self mocks the requirements of another protocol`() {
    let mock = SelfConstraintChildMock<String>()
    Given(mock).parent().willReturn("parent")
    Given(mock).own().willReturn(1)
    #expect(mock.parent() == "parent")
    #expect(mock.own() == 1)

    let composition = SelfConstraintCompositionMock<String>()
    Given(composition).parent().willReturn("parent")
    Given(composition).other().willReturn(2)
    #expect(composition.parent() == "parent")
    #expect(composition.other() == 2)
}
