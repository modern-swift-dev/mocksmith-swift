import Mocksmith
import MocksmithTesting
import Testing

struct FixedUser: Equatable {
    let id: Int
}

protocol FixedRepository {
    associatedtype Entity: Equatable
    associatedtype Failure: Error
    func get(_ id: Int) throws -> Entity?
    func save(_ entities: [Entity])
    func result() -> Result<Entity, Failure>
}

// MARK: - Same-type requirements

@Mockable protocol FixedUserRepository: FixedRepository where Entity == FixedUser {
    var current: Entity { get set }
}

@Test private func `an associated type fixed by a child needs no generic argument`() throws {
    let mock = FixedUserRepositoryMock<Never>()
    let user = FixedUser(id: 1)
    Given(mock).get(.value(1)).willReturn(user)
    Given(mock).save(.any)
    Given(mock).current.willReturn(user)
    Given(mock).current(set: .any)

    #expect(try mock.get(1) == user)
    mock.save([user])
    mock.current = mock.current
    Verify(mock, 1).save(.value([user]))
    Verify(mock, 1).current(set: .value(user))
}

protocol FixedLeaf {
    associatedtype Entity
    func leaf() -> Entity
}

@Mockable protocol FixedLeafChild: FixedLeaf where Self.Entity == [String: Int] {}

@Test private func `a mock with only fixed types is not generic`() {
    let mock = FixedLeafChildMock()
    Given(mock).leaf().willReturn(["one": 1])
    #expect(mock.leaf() == ["one": 1])
}

@Mockable protocol EqualAssociatedPlugin where First == Second {
    associatedtype First: Hashable
    associatedtype Second: Sendable
    func convert(_ value: First) -> Second
}

@Mockable(.macro) private protocol EqualAssociatedMacro {
    associatedtype First: Hashable
    associatedtype Second: Sendable where First == Second
    func convert(_ value: First) -> Second
}

@Test private func `equal associated types share one generic parameter`() {
    let plugin = EqualAssociatedPluginMock<String>()
    Given(plugin).convert(.value("in")).willReturn("out")
    #expect(plugin.convert("in") == "out")

    let macro = EqualAssociatedMacroMock<Int>()
    Given(macro).convert(.value(1)).willReturn(2)
    #expect(macro.convert(1) == 2)
}

@Mockable protocol DirectFixedPlugin {
    associatedtype Item where Item == Int
    associatedtype Items: Collection where Items == [Item], Items.Element: Hashable
    associatedtype Free: Collection where Free.Element == Item
    func items(_ first: Item, _ free: Free) -> Items
}

@Mockable(.macro) private protocol DirectFixedMacro {
    associatedtype Item where Item == Int
    associatedtype Items: Collection where Items == [Item], Items.Element: Hashable
    associatedtype Free: Collection where Free.Element == Item
    func items(_ first: Item, _ free: Free) -> Items
}

@Test private func `a direct same type constraint fixes the associated type`() {
    let plugin = DirectFixedPluginMock<Set<Int>>()
    Given(plugin).items(.value(1), .any).willReturn([1, 2])
    #expect(plugin.items(1, [3]) == [1, 2])

    let macro = DirectFixedMacroMock<Set<Int>>()
    Given(macro).items(.value(1), .any).willReturn([1, 2])
    #expect(macro.items(1, [3]) == [1, 2])
}

protocol FixedElements {
    associatedtype Items: Sequence
    associatedtype Item where Item == Items.Element
    func first(_ items: Items) -> Item
}

@Mockable protocol FixedElementsChild: FixedElements where Items.Element == String {}

@Test private func `fixing an element type fixes the associated type equal to it`() {
    let mock = FixedElementsChildMock<[String]>()
    Given(mock).first(.value(["a"])).willReturn("a")
    #expect(mock.first(["a"]) == "a")
}

protocol FixedHandler {
    associatedtype Handler
    func register(_ handler: Handler, fallback: Handler?) -> Handler
}

@Mockable protocol FixedHandlerChild: FixedHandler where Handler == (Int) -> String {}

@Mockable(.macro) private protocol FixedHandlerMacro {
    associatedtype Handler where Handler == (Int) -> String
    func register(_ handler: Handler, fallback: Handler?) -> Handler
}

@Test private func `an associated type can be fixed to a function`() {
    let plugin = FixedHandlerChildMock()
    Given(plugin).register(.any, fallback: .any).willReturn { "plugin \($0)" }
    #expect(plugin.register({ _ in "" }, fallback: nil)(1) == "plugin 1")

    let macro = FixedHandlerMacroMock()
    Given(macro).register(.any, fallback: .any).willReturn { "macro \($0)" }
    #expect(macro.register({ _ in "" }, fallback: nil)(2) == "macro 2")
}

protocol FixedOwnedHandler {
    associatedtype Handler
    init(owned handler: consuming Handler)
    func send(_ handler: sending Handler) -> Int
    func consume(_ handler: consuming Handler, id: Int) -> Int
    func borrow(_ handler: borrowing Handler, id: Int) -> Int
    func replace(_ handler: inout Handler)
    subscript(_ handler: sending Handler) -> Int { get }
}

@Mockable protocol FixedOwnedHandlerChild: FixedOwnedHandler where Handler == (Int) -> String {}

@Mockable(.macro) private protocol FixedOwnedHandlerMacro {
    associatedtype Handler where Handler == (Int) -> String
    func send(_ handler: sending Handler) -> Int
    func consume(_ handler: consuming Self.Handler) -> Int
}

@Test private func `an associated type fixed to a function keeps its ownership modifiers`() {
    let plugin = FixedOwnedHandlerChildMock(owned: { "\($0)" })
    Given(plugin).send(.any).willReturn(1)
    Given(plugin).consume(.any, id: .value(2)).willReturn(2)
    Given(plugin).borrow(.any, id: .value(3)).willReturn(3)
    Given(plugin).replace(.any)
    Given(plugin).subscriptGet(.any).willReturn(4)
    var handler: (Int) -> String = { "handler \($0)" }
    plugin.replace(&handler)
    #expect(plugin.send { _ in "" } == 1)
    #expect(plugin.consume({ _ in "" }, id: 2) == 2)
    #expect(plugin.borrow(handler, id: 3) == 3)
    #expect(plugin[{ _ in "" }] == 4)
    #expect(Calls(plugin).replace(.any).lastArgument?(1) == "handler 1")

    let macro = FixedOwnedHandlerMacroMock()
    Given(macro).send(.any).willReturn(1)
    Given(macro).consume(.any).willReturn(2)
    #expect(macro.send { _ in "" } == 1)
    #expect(macro.consume { _ in "" } == 2)
}

// MARK: - Type aliases

@Mockable protocol AliasFixedChild: FixedLeaf {
    typealias Entity = FixedUser
    func own() -> Entity
}

@Test private func `a type alias in the child fixes the associated type`() {
    let mock = AliasFixedChildMock()
    Given(mock).leaf().willReturn(FixedUser(id: 1))
    Given(mock).own().willReturn(FixedUser(id: 2))
    #expect(mock.leaf().id == 1)
    #expect(mock.own().id == 2)
}

@Mockable protocol ConstraintAliasPlugin {
    typealias Key = String
    typealias Pair = (key: Key, value: Int)
    associatedtype Keys: Collection where Keys.Element == Key
    associatedtype Pairs: Sequence where Pairs.Element == Self.Pair
    func keys() -> Keys
    func pairs() -> Pairs
}

@Mockable(.macro) private protocol ConstraintAliasMacro {
    typealias Key = String
    associatedtype Keys: Collection where Keys.Element == Key
    func keys() -> Keys
}

protocol ConstraintAliasParent {
    typealias Key = String
    associatedtype Keys: Collection where Keys.Element == Key
    func keys() -> Keys
}

@Mockable protocol ConstraintAliasChild: ConstraintAliasParent {}

@Test private func `a type alias of the protocol can constrain an associated type`() {
    let plugin = ConstraintAliasPluginMock<[String], [(key: String, value: Int)]>()
    Given(plugin).keys().willReturn(["a"])
    Given(plugin).pairs().willReturn([(key: "a", value: 1)])
    #expect(plugin.keys() == ["a"])
    #expect(plugin.pairs().map(\.value) == [1])

    let macro = ConstraintAliasMacroMock<Set<String>>()
    Given(macro).keys().willReturn(["b"])
    #expect(macro.keys() == ["b"])

    let child = ConstraintAliasChildMock<[String]>()
    Given(child).keys().willReturn(["c"])
    #expect(child.keys() == ["c"])
}

// MARK: - Narrowing by redeclaration

protocol NarrowedParent {
    associatedtype ID
    associatedtype Entity
    var id: ID { get }
    func load() throws -> [Entity]
    func save(_ entity: Entity, id: ID)
}

@Mockable protocol NarrowedChild: NarrowedParent {
    var id: Int { get }
    func load() throws -> [FixedUser]
    func save(_ entity: FixedUser, id: Int)
}

@Mockable protocol NarrowedOverload: NarrowedParent {
    func save(_ entity: FixedUser, id: Int)
}

@Test private func `redeclaring a requirement with a concrete type narrows the associated type`() throws {
    let mock = NarrowedChildMock()
    let user = FixedUser(id: 1)
    Given(mock).id.willReturn(2)
    Given(mock).load().willReturn([user])
    Given(mock).save(.any, id: .any)
    #expect(mock.id == 2)
    #expect(try mock.load() == [user])
    mock.save(user, id: 3)
    Verify(mock, 1).save(.value(user), id: .value(3))
}

@Test private func `a redeclaration with other parameter types is an overload`() {
    let mock = NarrowedOverloadMock<String, String>()
    Given(mock).save(Parameter<FixedUser>.any, id: .any)
    Given(mock).save(Parameter<String>.any, id: .any)
    mock.save(FixedUser(id: 1), id: 2)
    mock.save("entity", id: "id")
    Verify(mock, 1).save(.value("entity"), id: .value("id"))
}

struct FixedPage<Entity, Failure: Error> {
    let entity: Entity
}

protocol NestedNarrowedParent {
    associatedtype Key: Hashable
    associatedtype Entity
    associatedtype Failure: Error
    func table() -> [Key: [Entity]]
    func page() -> FixedPage<Entity, Failure>
}

@Mockable protocol NestedNarrowedChild: NestedNarrowedParent {
    func table() -> [String: [Int]]
    func page() -> FixedPage<Int, Never>
}

@Test private func `a redeclaration narrows associated types inside other types`() {
    let mock = NestedNarrowedChildMock()
    Given(mock).table().willReturn(["one": [1]])
    Given(mock).page().willReturn(FixedPage(entity: 2))
    #expect(mock.table() == ["one": [1]])
    #expect(mock.page().entity == 2)
}

typealias FixedList<Element> = [Element]

protocol AliasedParent {
    associatedtype Entity
    typealias Items = [Entity]
    typealias Page = FixedPage<Entity, Never>
    var items: [Entity] { get }
    var list: [Entity] { get }
    var page: FixedPage<Entity, Never> { get }
    var load: @Sendable (Entity) throws -> Void { get }
}

@Mockable protocol AliasedChild: AliasedParent {
    var items: Items { get set }
    var list: FixedList<Entity> { get }
    var page: Page { get }
    // swiftformat:disable:next redundantTypedThrows
    var load: @Sendable (Entity) throws(any Error) -> Void { get }
}

@Test private func `a property restated through an alias does not narrow the associated type`() {
    let mock = AliasedChildMock<Int>()
    Given(mock).items.willReturn([1])
    Given(mock).items(set: .any)
    Given(mock).list.willReturn([2])
    Given(mock).page.willReturn(FixedPage(entity: 3))
    mock.items = mock.items
    Verify(mock, 1).items(set: .value([1]))
    #expect(mock.list == [2])
    #expect(mock.page.entity == 3)
}

protocol OverloadedConverter {
    associatedtype Input
    associatedtype Output
    func value() -> Input
    func values() -> Input
}

@Mockable protocol OverloadedBidirectional: OverloadedConverter {
    func value() -> Output
    func values() -> [Output]
}

@Mockable protocol OverloadedConcrete: OverloadedConverter {
    func value() -> String
    func value() -> Int
    func values<Value>(_ value: Value) -> Value
}

@Test private func `results that do not decide an associated type are overloads`() {
    let bidirectional = OverloadedBidirectionalMock<Int, String>()
    Given(bidirectional).value(returning: Int.self).willReturn(1)
    Given(bidirectional).value(returning: String.self).willReturn("one")
    Given(bidirectional).values(returning: Int.self).willReturn(2)
    Given(bidirectional).values(returning: [String].self).willReturn(["two"])
    #expect(bidirectional.value() as Int == 1)
    #expect(bidirectional.value() as String == "one")
    #expect(bidirectional.values() as Int == 2)
    #expect(bidirectional.values() as [String] == ["two"])

    let concrete = OverloadedConcreteMock<Bool, Bool>()
    Given(concrete).value(returning: Bool.self).willReturn(true)
    Given(concrete).value(returning: String.self).willReturn("one")
    Given(concrete).value(returning: Int.self).willReturn(1)
    #expect(concrete.value() as Bool)
    #expect(concrete.value() as String == "one")
    #expect(concrete.value() as Int == 1)
}

// MARK: - Names that need backticks

protocol `Escaped Repository` {
    associatedtype Item: Equatable
    associatedtype `Raw Key`: Hashable
    var `default`: Item { get }
    func load(_ key: `Raw Key`) throws -> [Item]
}

@Mockable protocol FixedEscapedRepository: `Escaped Repository` where Item == Int {
    func load(_ key: `Raw Key`) -> [Int]
}

@Mockable protocol NarrowedEscapedRepository: `Escaped Repository` where `Raw Key` == String {
    var `default`: Int { get }
}

@Mockable(.macro) private protocol EscapedAssociatedMacro {
    associatedtype `Raw Item` where `Raw Item` == Int
    associatedtype `Raw Items`: Collection where `Raw Items`.Element == Self.`Raw Item`
    func first(_ items: `Raw Items`) -> `Raw Item`
}

@Test private func `associated types with backticks can be fixed`() throws {
    let fixed = FixedEscapedRepositoryMock<String>()
    Given(fixed).default.willReturn(1)
    Given(fixed).load(.value("key")).willReturn([2])
    #expect(fixed.default == 1)
    #expect(fixed.load("key") == [2])

    let narrowed = NarrowedEscapedRepositoryMock()
    Given(narrowed).default.willReturn(3)
    Given(narrowed).load(.value("key")).willReturn([4])
    #expect(narrowed.default == 3)
    #expect(try narrowed.load("key") == [4])

    let macro = EscapedAssociatedMacroMock<Set<Int>>()
    Given(macro).first(.any).willReturn(5)
    #expect(macro.first([1]) == 5)
}

protocol FixedElementStore {
    associatedtype Item
    associatedtype Items: Collection where Items.Element == Item
    func all() -> Items
    func add(_ item: Item)
}

@Mockable protocol FixedListStore: FixedElementStore where Items == [Item] {}
@Mockable protocol FixedSetStore: FixedElementStore where Item: Hashable, Set<Item> == Items {}
@Mockable protocol FixedNumberStore: FixedElementStore where Items == [Item], Item == Int {}

@Mockable(.macro) private protocol FixedPageMacro {
    typealias Page = [Item]
    associatedtype Pages: Collection where Pages.Element == Page, Pages == [Page]
    associatedtype Item where Pages.Element.Element == Item
    func all() -> Pages
}

@Test private func `a collection can be fixed in terms of its own element`() {
    let list = FixedListStoreMock<String>()
    Given(list).all().willReturn(["a"])
    Given(list).add(.any)
    list.add("b")
    #expect(list.all() == ["a"])
    Verify(list, 1).add(.value("b"))

    let set = FixedSetStoreMock<String>()
    Given(set).all().willReturn(["a"])
    #expect(set.all() == Set(["a"]))

    let numbers = FixedNumberStoreMock()
    Given(numbers).all().willReturn([1])
    #expect(numbers.all() == [1])

    let pages = FixedPageMacroMock<Int>()
    Given(pages).all().willReturn([[1], [2]])
    #expect(pages.all() == [[1], [2]])
}

// MARK: - Fixed types that change how a requirement is mocked

protocol FixedCallback {
    associatedtype Callback
    associatedtype Failure: Error
    var callback: Callback { get set }
    var fallback: Callback? { get }
    func run() throws(Failure) -> Callback
}

@Mockable protocol FixedCallbackChild: FixedCallback where Callback == @Sendable (Int) -> String, Failure == Never {}

@Mockable(.macro) private protocol FixedCallbackMacro {
    associatedtype Callback where Callback == (Int) -> String
    var callback: Callback { get set }
}

@Test private func `a property of an associated type fixed to a closure is mocked`() {
    let plugin = FixedCallbackChildMock()
    Given(plugin).callback.willReturn { "stubbed \($0)" }
    Given(plugin).callback(set: .any)
    Given(plugin).fallback.willReturn(nil)
    #expect(plugin.callback(1) == "stubbed 1")
    plugin.callback = { "set \($0)" }
    Verify(plugin, 1).callback(set: .any)
    #expect(plugin.fallback == nil)

    let macro = FixedCallbackMacroMock()
    let state = MockState(macro).callback(initial: { "initial \($0)" })
    #expect(macro.callback(1) == "initial 1")
    macro.callback = { "changed \($0)" }
    #expect(state.value(2) == "changed 2")
}

protocol FixedFailure {
    associatedtype Failure: Error
    var count: Int { get throws(Failure) }
    func load(_ value: @autoclosure () throws(Failure) -> Int) throws(Failure) -> Int
}

@Mockable protocol FixedToNever: FixedFailure where Failure == (Swift::Never) {}
@Mockable protocol FixedToAnyError: FixedFailure where Failure == any Error {}

@Mockable(.macro) private protocol FixedErrorMacro {
    associatedtype Failure where Failure == any Swift::Error
    func load() throws(Failure) -> Int
    func never() throws(Swift::Never) -> Int
}

private struct FixedError: Error, Equatable {}

@Test private func `a typed error fixed to Never makes a requirement nonthrowing`() {
    let mock = FixedCallbackChildMock()
    Given(mock).run().willReturn { "ran \($0)" }
    #expect(mock.run()(1) == "ran 1")

    let never = FixedToNeverMock()
    Given(never).count.willReturn(1)
    Given(never).load(.value(2)).willReturn(3)
    #expect(never.count == 1)
    #expect(never.load(2) == 3)
}

@Test private func `a typed error fixed to any error makes a requirement throw any error`() {
    let mock = FixedToAnyErrorMock()
    Given(mock).load(.any).willThrow(FixedError())
    #expect(throws: FixedError()) {
        try mock.load(1)
    }

    let macro = FixedErrorMacroMock()
    Given(macro).load().willThrow(FixedError())
    Given(macro).never().willReturn(1)
    #expect(throws: FixedError()) {
        try macro.load()
    }
    #expect(macro.never() == 1)
}
