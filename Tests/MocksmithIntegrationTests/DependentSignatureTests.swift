import Mocksmith
import MocksmithTesting
import Testing

// Generic clauses, labels, and error types keep the exact spelling under test.
// swiftformat:disable opaqueGenericParameters redundantThrows redundantTypedThrows

enum DependentFailure: Error, Equatable {
    case code(Int)
}

// MARK: - Opaque parameters over dependent types

@Mockable
protocol OpaqueDependentPlugin {
    associatedtype Item: Equatable
    init(items: some Sequence<Item>)
    init(copies: some Collection<Self>)
    func load(_ items: some Sequence<Item>) -> Item
    func merge(_ others: some Collection<Self>, with items: some Collection<Self.Item>) -> Int
    subscript(items: some Sequence<Item>) -> Int { get set }
    subscript(copies copies: some Collection<Self>) -> Int { get }
}

@Mockable(.macro)
private protocol OpaqueDependentMacro {
    associatedtype Item: Equatable
    init(items: some Sequence<Item>)
    func load(_ items: some Sequence<Item>) -> Item
    subscript(copies copies: some Collection<Self>) -> Int { get }
}

@Test private func `opaque parameters over associated types and Self are matched`() {
    let plugin = OpaqueDependentPluginMock<Int>(items: [1, 2])
    Verify(plugin, 1).initializer(items: .value([1, 2]))
    Given(plugin).load(.value([3])).willReturn(4)
    Given(plugin).merge(Parameter<[OpaqueDependentPluginMock<Int>]>.any, with: .value([5])).willReturn(6)
    Given(plugin).subscriptGet(items: .value([7])).willReturn(8)
    Given(plugin).subscriptSet(items: Parameter<[Int]>.any, value: .any)
    Given(plugin).subscriptGet(copies: Parameter<[OpaqueDependentPluginMock<Int>]>.any).willAnswer { $0.count }
    #expect(plugin.load([3]) == 4)
    #expect(plugin.merge([plugin], with: [5]) == 6)
    #expect(plugin[[7]] == 8)
    plugin[[9]] = 10
    #expect(plugin[copies: [plugin, plugin]] == 2)
    Verify(plugin, 1).merge(Parameter<[OpaqueDependentPluginMock<Int>]>.any, with: .value([5]))
    Verify(plugin, 1).subscriptSet(items: .value([9]), value: .value(10))
    let copy = OpaqueDependentPluginMock<Int>(copies: [plugin])
    Verify(copy, 1).initializer(copies: Parameter<[OpaqueDependentPluginMock<Int>]>.matching { $0.count == 1 })

    let macro = OpaqueDependentMacroMock<String>(items: ["a"])
    Given(macro).load(.value(["b"])).willReturn("c")
    #expect(macro.load(["b"]) == "c")
    Verify(macro, 1).initializer(items: .value(["a"]))
}

// MARK: - Dependent types in generic parameter clauses

@Mockable
protocol DependentClausePlugin {
    associatedtype Item: Hashable
    init<Items: Sequence<Item>>(clause items: Items)
    func own<Items: Sequence<Item>>(_ items: Items) -> Int
    func qualified<Items: Sequence<Self.Item>, Key: Hashable>(_ items: Items, key: Key) -> Item
    func copies<Copies: Collection<Self>>(_ copies: Copies) -> Int
    static func shared<Items: Sequence<Self.Item>>(_ items: Items) -> Int
    subscript<Items: Sequence<Self.Item>>(_ items: Items) -> Int { get }
    subscript<Copies: Collection<Self>>(copies copies: Copies) -> Int { get }
}

@Mockable(.macro)
private protocol DependentClauseMacro {
    associatedtype Item: Hashable
    func qualified<Items: Sequence<Self.Item>>(_ items: Items) -> Item
    func copies<Copies: Collection<Self>>(_ copies: Copies) -> Int
}

@Test(.isolatedStaticMocks) private func `generic clauses over associated types and Self are matched`() {
    let plugin = DependentClausePluginMock<Int>(clause: [1])
    Verify(plugin, 1).initializer(clause: .value([1]))
    Given(plugin).own(.value([2])).willReturn(3)
    Given(plugin).qualified(.value([4]), key: .value("a")).willReturn(5)
    Given(plugin).copies(Parameter<[DependentClausePluginMock<Int>]>.any).willAnswer { $0.count }
    Given(plugin).subscriptGet(.value([6])).willReturn(7)
    Given(plugin).subscriptGet(copies: Parameter<[DependentClausePluginMock<Int>]>.any).willReturn(8)
    Given(DependentClausePluginMock<Int>.self).shared(.value([9])).willReturn(10)
    #expect(plugin.own([2]) == 3)
    #expect(plugin.qualified([4], key: "a") == 5)
    #expect(plugin.copies([plugin]) == 1)
    #expect(plugin[[6]] == 7)
    #expect(plugin[copies: [plugin]] == 8)
    #expect(DependentClausePluginMock<Int>.shared([9]) == 10)
    Verify(plugin, 1).qualified(.value([4]), key: .value("a"))

    let macro = DependentClauseMacroMock<String>()
    Given(macro).qualified(.value(["a"])).willReturn("b")
    Given(macro).copies(Parameter<[DependentClauseMacroMock<String>]>.any).willReturn(11)
    #expect(macro.qualified(["a"]) == "b")
    #expect(macro.copies([macro]) == 11)
}

// MARK: - Dependent typed errors

@Mockable
protocol DependentErrorPlugin {
    associatedtype Failure: Error
    init(failing: Int) throws(Self.Failure)
    func load() throws(Self.Failure) -> Int
    func fetch(_ id: Int) async throws(Self.Failure) -> Int
    func unqualified() throws(Failure)
    static func shared() throws(Self.Failure) -> Int
    var value: Int { get throws(Self.Failure) }
    subscript(id: Int) -> Int { get throws(Self.Failure) }
}

@Mockable(.macro)
private protocol DependentErrorMacro {
    associatedtype Failure: Error
    func load() throws(Self.Failure) -> Int
    var value: Int { get throws(Self.Failure) }
    subscript(id: Int) -> Int { get async throws(Self.Failure) }
}

@Test(.isolatedStaticMocks) private func `typed errors over associated types are stubbed and thrown`() async throws {
    let plugin = try DependentErrorPluginMock<DependentFailure>(failing: 0)
    Verify(plugin, 1).initializer(failing: .value(0))
    Given(plugin).load().willThrow(.code(1)).thenReturn(2)
    Given(plugin).fetch(.any).willThrow(.code(3))
    Given(plugin).unqualified().willThrow(.code(4))
    Given(plugin).value.willThrow(.code(5))
    Given(plugin).subscriptGet(id: .value(6)).willThrow(.code(6))
    Given(DependentErrorPluginMock<DependentFailure>.self).shared().willThrow(.code(7))
    #expect(throws: DependentFailure.code(1)) { try plugin.load() }
    #expect(try plugin.load() == 2)
    await #expect(throws: DependentFailure.code(3)) { try await plugin.fetch(1) }
    #expect(throws: DependentFailure.code(4)) { try plugin.unqualified() }
    #expect(throws: DependentFailure.code(5)) { try plugin.value }
    #expect(throws: DependentFailure.code(6)) { try plugin[6] }
    #expect(throws: DependentFailure.code(7)) { try DependentErrorPluginMock<DependentFailure>.shared() }

    let macro = DependentErrorMacroMock<DependentFailure>()
    let state = MockState(macro).value(initial: .success(8))
    #expect(try macro.value == 8)
    state.fail(with: .code(9))
    #expect(throws: DependentFailure.code(9)) { try macro.value }
    Given(macro).subscriptGet(id: .any).willThrow(.code(10))
    await #expect(throws: DependentFailure.code(10)) { try await macro[0] }
}

// MARK: - throws(Never)

@Mockable
protocol NeverThrowingPlugin {
    init(count: Int) throws(Never)
    func load() throws(Never) -> Int
    func fetch() async throws(Swift.Never) -> Int?
    func save(_ value: Int) throws(Never)
    var value: Int { get throws(Never) }
    subscript(id: Int) -> Int? { get throws(Never) }
}

@Mockable(.macro)
private protocol NeverThrowingMacro {
    func load() throws(Never) -> Int
    var value: Int { get throws(Never) }
}

@Test private func `requirements that throw Never behave as nonthrowing`() async {
    let plugin = NeverThrowingPluginMock(count: 1)
    Given(plugin).load().willReturn(2)
    Given(plugin).fetch().willReturn(3)
    Given(plugin).save(.any)
    let state = MockState(plugin).value(initial: 4)
    Given(plugin).subscriptGet(id: .any).willReturn(5)
    #expect(plugin.load() == 2)
    #expect(await plugin.fetch() == 3)
    plugin.save(6)
    #expect(plugin.value == 4)
    state.value = 7
    #expect(plugin.value == 7)
    #expect(plugin[0] == 5)
    Verify(plugin, 1).save(.value(6))

    // Default policies supply results only for nonthrowing members.
    let relaxed = NeverThrowingPluginMock(count: 1, defaults: .voidAndOptional)
    relaxed.save(8)
    #expect(await relaxed.fetch() == nil)
    #expect(relaxed[0] == nil)

    let macro = NeverThrowingMacroMock()
    Given(macro).load().willReturn(9)
    Given(macro).value.willReturn(10)
    #expect(macro.load() == 9)
    #expect(macro.value == 10)
}

// MARK: - Generic parameters that arguments cannot determine

@Mockable
protocol TypeTokenPlugin {
    func build<Elements: RangeReplaceableCollection>(_ element: Elements.Element) -> Elements
    func label<Value>(Value: Int) -> Value
    func nested<Elements: Collection>(_ index: Elements.SubSequence.Index, _ values: [Elements.Element]) -> Elements?
    static func shared<Elements: RangeReplaceableCollection>(_ element: Elements.Element) -> Elements
    subscript<Elements: RangeReplaceableCollection>(element: Elements.Element) -> Elements { get set }
    @MockNoncopyable subscript(key: some Hashable) -> TypeToken { get }
}

struct TypeToken: ~Copyable {
    let raw: Int
}

@Mockable(.macro)
private protocol TypeTokenMacro {
    func build<Elements: RangeReplaceableCollection>(_ element: Elements.Element) -> Elements
    func label<Value>(Value: Int) -> Value
}

@Test(.isolatedStaticMocks) private func `generic parameters that arguments cannot determine take a type token`() {
    let plugin = TypeTokenPluginMock()
    Given(plugin).build(.value(1)).willReturn([1, 1])
    Given(plugin).label(Value: .value(2)).willReturn("two")
    Given(plugin).subscriptGet(element: .value("a")).willReturn(["a", "a"])
    Given(TypeTokenPluginMock.self).shared(.value(3)).willReturn([3])
    var performed: [Int] = []
    Perform(plugin).build(returning: [Int].self, .any) { performed.append($0) }
    let built: [Int] = plugin.build(1)
    let labeled: String = plugin.label(Value: 2)
    let subscripted: [String] = plugin["a"]
    let shared: [Int] = TypeTokenPluginMock.shared(3)
    #expect(built == [1, 1])
    #expect(labeled == "two")
    #expect(subscripted == ["a", "a"])
    #expect(shared == [3])
    #expect(performed == [1])
    Verify(plugin, 1).build(returning: [Int].self, .value(1))
    Verify(plugin, 0).build(returning: ContiguousArray<Int>.self, .value(1))
    Verify(plugin, 1).label(returning: String.self, Value: .value(2))
    Verify(plugin, 1).subscriptGet(returning: [String].self, element: .value("a"))
    Verify(TypeTokenPluginMock.self, 1).shared(returning: [Int].self, .value(3))

    let macro = TypeTokenMacroMock()
    Given(macro).build(.value("b")).willReturn(["b", "b"])
    let macroBuilt: [String] = macro.build("b")
    #expect(macroBuilt == ["b", "b"])
    Verify(macro, 1).build(returning: [String].self, .value("b"))
}

@Test private func `helpers without matchers take type tokens for opaque parameters`() {
    let plugin = TypeTokenPluginMock()
    Given(plugin).subscriptGet(key: Parameter<String>.any).willProduce { TypeToken(raw: 1) }
    #expect(plugin["a"].raw == 1)
    Verify(plugin, 1).subscriptGet(_MockOpaque0Type: String.self)
}

private struct TypeTokenError: Error, Equatable {}

@Mockable
protocol HandleTokenPlugin {
    func run<Output, Failure: Error>(_ body: (Int) throws(Failure) -> Output) throws(Failure) -> Output
    func visit<Element>(_ id: Int, body: (Element) -> Void) -> Int
    func attempt<Failure: Error>(_ id: Int, body: () throws(Failure) -> Void) throws(Failure)
}

@Mockable(.macro)
private protocol HandleTokenMacro {
    func visit<Element>(_ id: Int, body: (Element) -> Void) -> Int
}

@Test private func `generic parameters of a closure or a typed error can be given when stubbing`() {
    let plugin = HandleTokenPluginMock()
    Given(plugin).run(failureType: Never.self).willReturn(1)
    Given(plugin).run(returning: Bool.self).willThrow(TypeTokenError())
    Given(plugin).visit(elementType: String.self, .value(2)).willReturn(3)
    Given(plugin).attempt(failureType: Never.self, .any)
    Given(plugin).attempt(.any).willThrow(TypeTokenError())
    #expect(plugin.run { $0 } == 1)
    #expect(throws: TypeTokenError()) {
        try plugin.run { (_: Int) throws(TypeTokenError) -> Bool in true }
    }
    #expect(plugin.visit(2) { (_: String) in } == 3)
    plugin.attempt(4) {}
    #expect(throws: TypeTokenError()) {
        try plugin.attempt(5) { () throws(TypeTokenError) in }
    }

    let macro = HandleTokenMacroMock()
    Given(macro).visit(elementType: Bool.self, .any).willReturn(5)
    #expect(macro.visit(1) { (_: Bool) in } == 5)
}
