import Mocksmith
import MocksmithTesting
import Testing

struct ItemType: Equatable { var value = 0 }
struct ElementType: Equatable { var value = 0 }

// MARK: - Names of runtime types

@Mockable protocol RuntimeNamedPlugin {
    associatedtype Result
    associatedtype Parameter: Equatable
    associatedtype Count
    associatedtype Error: Swift.Error
    associatedtype Mock
    associatedtype Never
    associatedtype Void
    var checked: Result { get throws }
    var count: Count { get set }
    func run(_ parameter: Parameter) throws(Error) -> Result
    func generic(_ value: some Any, _ mock: Mock) async throws -> Never
    var made: Void { get }
}

@Mockable protocol ModuleNamedPlugin {
    associatedtype Swift
    associatedtype Mocksmith
    func modules(_ swift: Swift, _ mocksmith: Mocksmith) async throws
}

@Mockable(.macro) private protocol RuntimeNamedMacro {
    associatedtype Result
    associatedtype Parameter: Equatable
    associatedtype Count
    associatedtype Error: Swift.Error
    associatedtype Void
    var checked: Result { get throws }
    var count: Count { get set }
    func run(_ parameter: Parameter) throws(Error) -> Result
    var made: Void { get }
}

@Test private func `associated types can have the names of runtime types`() async throws {
    let plugin = RuntimeNamedPluginMock<String, Int, Bool, Error, Double, Character, Float>()
    Given(plugin).checked.willReturn("checked")
    Given(plugin).count.willReturn(true)
    Given(plugin).run(.value(1)).willReturn("one")
    Given(plugin).run(.value(2)).willThrow(.failed)
    Given(plugin).generic(.value(3), .any).willReturn("c")
    Given(plugin).made.willReturn(1.5)
    #expect(try plugin.checked == "checked")
    #expect(plugin.count)
    #expect(try plugin.run(1) == "one")
    #expect(throws: Error.failed) { try plugin.run(2) }
    #expect(try await plugin.generic(3, 1) == "c")
    #expect(plugin.made == 1.5)

    let modules = ModuleNamedPluginMock<Int, String>()
    Given(modules).modules(.any, .any).willSucceed()
    try await modules.modules(1, "two")
    Verify(modules, 1).modules(.value(1), .value("two"))

    let macro = RuntimeNamedMacroMock<String, Int, Bool, Error, Float>()
    Given(macro).checked.willReturn("checked")
    Given(macro).run(.value(1)).willReturn("one")
    Given(macro).made.willReturn(1.5)
    #expect(try macro.checked == "checked")
    #expect(try macro.run(1) == "one")
    #expect(macro.made == 1.5)
}

// MARK: - Names of generic parameters

@Mockable protocol NeighbourPlugin {
    associatedtype Item
    associatedtype Element: Equatable
    var item: Item { get }
    var type: ItemType { get }
    func pair<ElementType>(_ element: Element, _ other: ElementType) -> ElementType
    func shadow<Item>(_ item: Item, _ own: Self.Item) -> Self.Item
    func opaque<Item: Sequence<Element>>(_ item: Item) -> [Item]
    subscript<Item>(_ item: Item) -> Self.Item { get }
    init<Item>(item: Item, own: Self.Item)
}

@Mockable(.macro) private protocol NeighbourMacro {
    associatedtype Item
    associatedtype Element: Equatable
    var item: Item { get }
    var type: ItemType { get }
    func pair<ElementType>(_ element: Element, _ other: ElementType) -> ElementType
    func shadow<Item>(_ item: Item, _ own: Self.Item) -> Self.Item
    subscript<Item>(_ item: Item) -> Self.Item { get }
    init<Item>(item: Item, own: Self.Item)
}

@Test private func `an associated type works beside types and generic parameters with similar names`() {
    let plugin = NeighbourPluginMock<String, Int>(item: 1, own: "own")
    Given(plugin).item.willReturn("item")
    Given(plugin).type.willReturn(ItemType(value: 1))
    Given(plugin).pair(.value(1), .value(true)).willReturn(false)
    Given(plugin).shadow(.value(2), .value("own")).willReturn("shadow")
    Given(plugin).opaque(.value([1])).willReturn([[2]])
    Given(plugin).subscriptGet(.value(3)).willReturn("subscript")
    #expect(plugin.item == "item")
    #expect(plugin.type == ItemType(value: 1))
    #expect(plugin.pair(1, true) == false)
    #expect(plugin.shadow(2, "own") == "shadow")
    #expect(plugin.opaque([1]) == [[2]])
    #expect(plugin[3] == "subscript")
    Verify(plugin, 1).initializer(item: .value(1), own: .value("own"))

    let macro = NeighbourMacroMock<String, Int>(item: 1, own: "own")
    Given(macro).item.willReturn("item")
    Given(macro).type.willReturn(ItemType(value: 1))
    Given(macro).pair(.value(1), .value(true)).willReturn(false)
    Given(macro).shadow(.value(2), .value("own")).willReturn("shadow")
    Given(macro).subscriptGet(.value(3)).willReturn("subscript")
    #expect(macro.item == "item")
    #expect(macro.type == ItemType(value: 1))
    #expect(macro.pair(1, true) == false)
    #expect(macro.shadow(2, "own") == "shadow")
    #expect(macro[3] == "subscript")
    Verify(macro, 1).initializer(item: .value(1), own: .value("own"))
}

// MARK: - Associated types fixed by a child

protocol ShadowedStore {
    associatedtype Item
    associatedtype Key: Hashable
    func load<Item>(_ key: Key, default item: Item) -> Item
    func convert<ItemType>(_ item: Item, _ other: ItemType) -> [ItemType]
    func save<Item>(_ item: Item, _ own: Self.Item)
}

@Mockable protocol FreeShadowedStore: ShadowedStore {}

@Mockable protocol FixedShadowedStore: ShadowedStore where Item == ItemType {}

@Mockable(.macro) private protocol FixedShadowedMacro {
    associatedtype Item where Item == ItemType
    func convert<ItemType>(_ item: Item, _ other: ItemType) -> [ItemType]
}

@Test private func `an inherited associated type is not confused with a generic parameter`() {
    let free = FreeShadowedStoreMock<String, Int>()
    Given(free).load(.value(1), default: .value(false)).willReturn(true)
    Given(free).convert(.value("in"), .value(2)).willReturn([3])
    Given(free).save(.value(3), .any)
    #expect(free.load(1, default: false))
    #expect(free.convert("in", 2) == [3])
    free.save(3, "own")
    Verify(free, 1).save(.value(3), .value("own"))

    let fixed = FixedShadowedStoreMock<Int>()
    Given(fixed).load(.value(1), default: .value(false)).willReturn(true)
    Given(fixed).convert(.value(ItemType(value: 1)), .value(2)).willReturn([3])
    Given(fixed).save(.value(3), .any)
    #expect(fixed.load(1, default: false))
    #expect(fixed.convert(ItemType(value: 1), 2) == [3])
    fixed.save(3, ItemType(value: 4))
    Verify(fixed, 1).save(.value(3), .value(ItemType(value: 4)))

    let macro = FixedShadowedMacroMock()
    Given(macro).convert(.any, .value(2)).willReturn([3])
    #expect(macro.convert(ItemType(value: 1), 2) == [3])
}
