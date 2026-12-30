import Mocksmith
import MocksmithTesting
import Testing

// Keep every generic parameter spelled in the clause under test.
// swiftformat:disable opaqueGenericParameters

// MARK: - Several generic parameters

struct GenericsToken: ~Copyable {
    let raw: Int
}

@Mockable
protocol MultipleGenericsPlugin {
    init<Key: Hashable, Value>(key: Key, value: Value)
    func pair<First, Second>(_ first: First, with second: Second) -> Int
    func convert<Input: Sendable, Output: Equatable>(_ input: Input) -> Output
    func collect<Output, each Input>(_ inputs: repeat each Input) -> Output
    static func shared<First, Second>(_ first: First, _ second: Second) -> String
    subscript<Key: Hashable, Value>(_ key: Key, fallback fallback: Value) -> Value { get set }
    subscript<Output, each Input>(inputs values: repeat each Input) -> Output { get }
    @MockNoncopyable func exchange<Input: ~Copyable, Output>(_ input: consuming Input) -> Output
}

@Mockable(.macro)
private protocol MultipleGenericsMacro {
    init<Key: Hashable, Value>(key: Key, value: Value)
    func pair<First, Second>(_ first: First, with second: Second) -> Int
    func collect<each Input, Output>(_ inputs: repeat each Input) -> Output
    subscript<Key: Hashable, Value>(_ key: Key, fallback fallback: Value) -> Value { get set }
}

@Test private func `methods with several generic parameters are stubbed and verified`() {
    let plugin = MultipleGenericsPluginMock(key: "key", value: 1)
    Given(plugin).pair(.value(1), with: .value("a")).willReturn(3)
    Given(plugin).pair(Parameter<Bool>.any, with: Parameter<Int>.any).willReturn(4)
    Given(plugin).convert(.value(5)).willReturn("five")
    #expect(plugin.pair(1, with: "a") == 3)
    #expect(plugin.pair(true, with: 2) == 4)
    let converted: String = plugin.convert(5)
    #expect(converted == "five")
    Verify(plugin, 1).pair(.value(1), with: .value("a"))
    Verify(plugin, 1).pair(.value(true), with: .value(2))
    Verify(plugin, 1).convert(returning: String.self, .value(5))

    let macro = MultipleGenericsMacroMock(key: "key", value: 1)
    Given(macro).pair(.value(1), with: .value("a")).willReturn(6)
    #expect(macro.pair(1, with: "a") == 6)
    Verify(macro, 1).pair(.value(1), with: .value("a"))
}

@Test(.isolatedStaticMocks) private func `static methods with several generic parameters are stubbed and verified`() {
    Given(MultipleGenericsPluginMock.self).shared(.value(1), .value("a")).willReturn("shared")
    #expect(MultipleGenericsPluginMock.shared(1, "a") == "shared")
    Verify(MultipleGenericsPluginMock.self, 1).shared(.value(1), .value("a"))
}

@Test private func `initializers with several generic parameters are verified`() {
    let plugin = MultipleGenericsPluginMock(key: "key", value: 1)
    Verify(plugin, 1).initializer(key: .value("key"), value: .value(1))
    Verify(plugin, 0).initializer(key: Parameter<Int>.any, value: Parameter<Int>.any)

    let macro = MultipleGenericsMacroMock(key: 2, value: "two")
    Verify(macro, 1).initializer(key: .value(2), value: .value("two"))
}

@Test private func `subscripts with several generic parameters are stubbed and verified`() {
    let plugin = MultipleGenericsPluginMock(key: 0, value: 0)
    Given(plugin).subscriptGet(.value("a"), fallback: .value(1)).willReturn(2)
    Given(plugin).subscriptSet(Parameter<String>.any, fallback: .any, value: Parameter<Int>.any)
    #expect(plugin["a", fallback: 1] == 2)
    plugin["b", fallback: 3] = 4
    Verify(plugin, 1).subscriptGet(.value("a"), fallback: .value(1))
    Verify(plugin, 1).subscriptSet(.value("b"), fallback: .value(3), value: .value(4))

    let macro = MultipleGenericsMacroMock(key: 0, value: 0)
    Given(macro).subscriptGet(.value(1), fallback: .value("x")).willReturn("y")
    #expect(macro[1, fallback: "x"] == "y")
}

@Test private func `packs mixed with ordinary generic parameters are stubbed and verified`() {
    let plugin = MultipleGenericsPluginMock(key: 0, value: 0)
    Given(plugin).collect(.value(1), .value("a")).willReturn(true)
    Given(plugin).subscriptGet(inputs: .value(2)).willReturn("two")
    let collected: Bool = plugin.collect(1, "a")
    let subscripted: String = plugin[inputs: 2]
    #expect(collected)
    #expect(subscripted == "two")
    Verify(plugin, 1).collect(returning: Bool.self, .value(1), .value("a"))
    Verify(plugin, 1).subscriptGet(returning: String.self, inputs: .value(2))

    let macro = MultipleGenericsMacroMock(key: 0, value: 0)
    Given(macro).collect(.value(1), .value("a")).willReturn(3)
    let macroCollected: Int = macro.collect(1, "a")
    #expect(macroCollected == 3)
}

@Test private func `noncopyable generic parameters mix with ordinary ones`() {
    let plugin = MultipleGenericsPluginMock(key: 0, value: 0)
    Given(plugin).exchange(Parameter<GenericsToken>.matching { $0.raw == 7 }).willProduce { "seven" }
    let exchanged: String = plugin.exchange(GenericsToken(raw: 7))
    #expect(exchanged == "seven")
    Verify(plugin, 1).exchange(inputType: GenericsToken.self, returning: String.self)
}

// MARK: - Several where requirements on an inheriting protocol

protocol WhereRequirementsBase {
    associatedtype First
    associatedtype Second
    func first() -> First
    func second(_ value: Second)
}

protocol WhereRequirementsParent: WhereRequirementsBase where First: Equatable, Second: Hashable {}

@Mockable
protocol WhereRequirementsChild: WhereRequirementsBase where First: Equatable, Second: Hashable {}

@Mockable
protocol WhereRequirementsGrandchild: WhereRequirementsParent where First: Sendable, Second: Sendable {}

@Test private func `several where requirements on the child constrain its mock`() {
    let mock = WhereRequirementsChildMock<Int, String>()
    Given(mock).first().willReturn(1)
    Given(mock).second(.value("a"))
    #expect(mock.first() == 1)
    mock.second("a")
    Verify(mock, 1).second(.value("a"))
}

@Test private func `several where requirements on a parent constrain the mock`() {
    let mock = WhereRequirementsGrandchildMock<Int, String>()
    Given(mock).first().willReturn(2)
    Given(mock).second(.any)
    #expect(mock.first() == 2)
    mock.second("b")
    Verify(mock, 1).second(.value("b"))
}
