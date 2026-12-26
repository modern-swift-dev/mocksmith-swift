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

@Test private func `members named like DSL storage are stubbed and verified`() {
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

@Test private func `parameterless subscript is stubbed and verified`() {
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

// MARK: - Backticked property names

@Mockable
protocol BacktickedPropertyPlugin {
    var `default`: Int { get set }
}

@Mockable(.macro)
private protocol BacktickedPropertyMacro {
    var `default`: Int { get set }
}

@Test private func `backticked property is stubbed and verified`() {
    let plugin = BacktickedPropertyPluginMock()
    Given(plugin).default.willReturn(1)
    Given(plugin).default(set: .any)
    #expect(plugin.default == 1)
    plugin.default = 2
    Verify(plugin, 1).default()
    Verify(plugin, 1).default(set: .value(2))

    let macro = BacktickedPropertyMacroMock()
    let state = MockState(macro).default(initial: 3)
    macro.default = 4
    #expect(macro.default == 4)
    #expect(state.value == 4)
}

// MARK: - Parameters named like generated locals

@Mockable
protocol GeneratedLocalNamesPlugin {
    init(member: some Any)
    func store(_ member: some Any) -> Int
    subscript(member: some Any) -> Int { get }
}

@Mockable(.macro)
private protocol GeneratedLocalNamesMacro {
    init(member: some Any)
    func store(_ member: some Any) -> Int
    subscript(member: some Any) -> Int { get }
}

@Test private func `parameters named like generated locals are recorded`() {
    let plugin = GeneratedLocalNamesPluginMock(member: 1)
    Given(plugin).store(.value("a")).willReturn(2)
    Given(plugin).subscriptGet(member: .value(true)).willReturn(3)
    #expect(plugin.store("a") == 2)
    #expect(plugin[true] == 3)
    Verify(plugin, 1).initializer(member: .value(1))
    Verify(plugin, 1).store(.value("a"))

    let macro = GeneratedLocalNamesMacroMock(member: "b")
    Given(macro).store(.value(4)).willReturn(5)
    #expect(macro.store(4) == 5)
    Verify(macro, 1).initializer(member: .value("b"))
}

// MARK: - Void spelled as an empty tuple or qualified name

// swiftformat:disable void redundantVoidReturnType
// swiftlint:disable void_return redundant_void_return
@Mockable
protocol VoidSpellingsPlugin {
    func tuple() -> ()
    func qualified() -> Swift.Void
    func waiting() async -> ()
    var empty: () { get }
    subscript(index: Int) -> () { get }
}

@Mockable(.macro)
private protocol VoidSpellingsMacro {
    func tuple() -> ()
    func qualified() -> Swift.Void
    func waiting() async -> ()
    var empty: () { get }
    subscript(index: Int) -> () { get }
}

// swiftlint:enable void_return redundant_void_return
// swiftformat:enable void redundantVoidReturnType

@Test private func `void spellings are stubbed without a return value`() async {
    let plugin = VoidSpellingsPluginMock()
    Given(plugin).tuple()
    Given(plugin).qualified()
    Given(plugin).waiting()
    Given(plugin).empty
    Given(plugin).subscriptGet(index: .any)
    plugin.tuple()
    plugin.qualified()
    await plugin.waiting()
    plugin.empty
    plugin[1]
    Verify(plugin, 1).tuple()
    Verify(plugin, 1).subscriptGet(index: .value(1))

    let macro = VoidSpellingsMacroMock()
    Given(macro).tuple()
    Given(macro).waiting()
    macro.tuple()
    await macro.waiting()
    Verify(macro, 1).waiting()

    let lenient = VoidSpellingsMacroMock(defaults: .void)
    lenient.qualified()
    lenient[2]
    Verify(lenient, 1).qualified()
}

// MARK: - Parameter specifiers and @escaping on every member kind

@Mockable
protocol ParameterSpecifiersPlugin {
    init(handler: @escaping () -> Void)
    func run(isolation: isolated any Actor?) -> Int
    subscript(handler: @escaping () -> Void) -> Int { get }
}

@Mockable(.macro)
private protocol ParameterSpecifiersMacro {
    init(handler: @escaping () -> Void)
    func run(isolation: isolated any Actor?) -> Int
    subscript(handler: @escaping () -> Void) -> Int { get }
}

@Test private func `parameter specifiers are dropped from recorded types`() {
    var handled = 0
    let plugin = ParameterSpecifiersPluginMock { handled += 1 }
    Given(plugin).run(isolation: .any).willReturn(1)
    Given(plugin).subscriptGet(handler: .any).willReturn(3)
    #expect(plugin.run(isolation: nil) == 1)
    #expect(plugin[{ handled += 1 }] == 3)
    Calls(plugin).initializer(handler: .any).lastArgument?()
    #expect(handled == 1)

    let macro = ParameterSpecifiersMacroMock {}
    Given(macro).run(isolation: .any).willReturn(4)
    Given(macro).subscriptGet(handler: .any).willReturn(5)
    #expect(macro.run(isolation: nil) == 4)
    #expect(macro[{}] == 5)
    Verify(macro, 1).initializer(handler: .any)
}

// MARK: - Ownership specifiers on copyable parameters

@Mockable
protocol CopyableOwnershipPlugin {
    init(seed: borrowing[Int])
    func sum(_ values: borrowing [Int]) -> Int
    func store(_ values: consuming [Int]) async
    func merge(_ first: borrowing [Int], with second: consuming [Int], offset: Int) throws -> Int
    init(name: borrowing String, tags: borrowing[String])
}

@Mockable(.macro)
private protocol CopyableOwnershipMacro {
    init(seed: borrowing[Int])
    func sum(_ values: borrowing [Int]) -> Int
    func store(_ values: consuming [Int]) async
    func merge(_ first: borrowing [Int], with second: consuming [Int], offset: Int) throws -> Int
    init(name: borrowing String, tags: borrowing[String])
}

@Test private func `copyable ownership parameters are copied when recorded`() async throws {
    var performed: [[Int]] = []
    let plugin = CopyableOwnershipPluginMock(seed: [0])
    Given(plugin).sum(.value([1, 2])).willReturn(3)
    Given(plugin).store(.any)
    Perform(plugin).sum(.any) { performed.append($0) }
    #expect(plugin.sum([1, 2]) == 3)
    await plugin.store([5])
    #expect(performed == [[1, 2]])
    Given(plugin).merge(.any, with: .any, offset: .any).willAnswer { $0.count + $1.count + $2 }
    #expect(try plugin.merge([1], with: [2, 3], offset: 10) == 13)
    Verify(plugin, 1).merge(.value([1]), with: .value([2, 3]), offset: .value(10))
    _ = CopyableOwnershipPluginMock(name: "n", tags: ["t"])
    Verify(plugin, 1).initializer(seed: .value([0]))
    Verify(plugin, 1).store(.value([5]))

    let macro = CopyableOwnershipMacroMock(seed: [6])
    Given(macro).sum(.any).willAnswer { $0.reduce(0, +) }
    Given(macro).store(.any)
    #expect(macro.sum([1, 2, 3]) == 6)
    await macro.store([8])
    Verify(macro, 1).initializer(seed: .value([6]))
    Verify(macro, 1).sum(.value([1, 2, 3]))
    Verify(macro, 1).store(.value([8]))
    Given(macro).merge(.any, with: .any, offset: .any).willReturn(9)
    #expect(try macro.merge([], with: [], offset: 0) == 9)
    Verify(macro, 1).merge(.any, with: .any, offset: .value(0))
    _ = CopyableOwnershipMacroMock(name: "n", tags: [])
}

// MARK: - Mutating accessors

@Mockable
protocol MutatingAccessorsPlugin {
    var value: Int { mutating get }
    subscript(index: Int) -> Int { mutating get }
}

@Mockable(.macro)
private protocol MutatingAccessorsMacro {
    var value: Int { mutating get }
    subscript(index: Int) -> Int { mutating get }
}

@Test private func `mutating accessors are witnessed by the mock class`() {
    let plugin = MutatingAccessorsPluginMock()
    Given(plugin).value.willReturn(1)
    Given(plugin).subscriptGet(index: .any).willReturn(2)
    #expect(plugin.value == 1)
    #expect(plugin[0] == 2)

    let macro = MutatingAccessorsMacroMock()
    Given(macro).value.willReturn(3)
    #expect(macro.value == 3)
    Verify(macro, 1).value()
}

// MARK: - Implicitly unwrapped optionals

// swiftlint:disable implicitly_unwrapped_optional
@Mockable
protocol ImplicitlyUnwrappedPlugin {
    var name: String! { get set }
    func load() -> String!
    func save(_ value: Int!)
    subscript(key: String!) -> Int! { get }
}

@Mockable(.macro)
private protocol ImplicitlyUnwrappedMacro {
    var name: String! { get set }
    func load() -> String!
    func save(_ value: Int!)
    subscript(key: String!) -> Int! { get }
}

// swiftlint:enable implicitly_unwrapped_optional

@Test private func `implicitly unwrapped optionals are recorded as optionals`() {
    let plugin = ImplicitlyUnwrappedPluginMock()
    Given(plugin).load().willReturn("loaded")
    Given(plugin).save(.value(nil))
    Given(plugin).subscriptGet(key: .value("a")).willReturn(1)
    #expect(plugin.load() == "loaded")
    plugin.save(nil)
    #expect(plugin["a"] == 1)
    Verify(plugin, 1).save(.value(nil))

    let lenient = ImplicitlyUnwrappedMacroMock(defaults: .voidAndOptional)
    #expect(lenient.load() == nil)
    #expect(lenient.name == nil)
    #expect(lenient[nil] == nil)
    lenient.save(1)
    Verify(lenient, 1).save(.value(1))
}

// MARK: - Autoclosure parameters

@Mockable
protocol AutoclosurePlugin {
    init(name: @autoclosure () -> String)
    func log(_ message: @autoclosure () -> String, level: Int)
    func evaluate(_ value: @autoclosure () throws -> Int) throws -> Int
    subscript(key: @autoclosure () -> String) -> Int { get }
}

@Mockable(.macro)
private protocol AutoclosureMacro {
    init(name: @autoclosure () -> String)
    func log(_ message: @autoclosure () -> String, level: Int)
    func evaluate(_ value: @autoclosure () throws -> Int) throws -> Int
    subscript(key: @autoclosure () -> String) -> Int { get }
}

@Test private func `autoclosure parameters are evaluated and recorded`() throws {
    let plugin = AutoclosurePluginMock(name: "plugin")
    Given(plugin).log(.any, level: .any)
    Given(plugin).evaluate(.value(2)).willReturn(3)
    plugin.log("message", level: 1)
    #expect(try plugin.evaluate(1 + 1) == 3)
    Verify(plugin, 1).initializer(name: .value("plugin"))
    Verify(plugin, 1).log(.value("message"), level: .value(1))
    #expect(Calls(plugin).log(.any, level: .any).lastArgument?.message == "message")

    let macro = AutoclosureMacroMock(name: "macro")
    Given(macro).evaluate(.any).willAnswer { $0 * 10 }
    #expect(try macro.evaluate(5) == 50)
    Verify(macro, 1).initializer(name: .value("macro"))
}

// MARK: - Sending results

final class SendingResultBox {
    var value = 0
}

@Mockable
protocol SendingResultPlugin {
    func make() -> sending SendingResultBox
    func find() -> sending String?
}

@Mockable(.macro)
private protocol SendingResultMacro {
    func make() -> sending SendingResultBox
    func find() -> sending String?
}

@Test private func `sending results are stubbed with their value type`() {
    let plugin = SendingResultPluginMock(defaults: .voidAndOptional)
    Given(plugin).make().willAnswer { SendingResultBox() }
    #expect(plugin.make().value == 0)
    #expect(plugin.find() == nil)

    let macro = SendingResultMacroMock()
    Given(macro).find().willReturn("found")
    #expect(macro.find() == "found")
}

// MARK: - Overloads that differ only in return type

@Mockable
protocol ReturnTypeOverloadsPlugin {
    func make() -> Int
    func make() -> String
    func parse(_ text: String) -> Int
    func parse(_ text: String) async -> String
}

@Mockable(.macro)
private protocol ReturnTypeOverloadsMacro {
    func make() -> Int
    func make() -> String
}

@Test private func `return type overloads take a returning metatype`() async {
    let plugin = ReturnTypeOverloadsPluginMock()
    var performed = 0
    Given(plugin).make(returning: Int.self).willReturn(1)
    Given(plugin).make(returning: String.self).willReturn("one")
    Given(plugin).parse(returning: Int.self, .value("2")).willReturn(2)
    Given(plugin).parse(returning: String.self, .any).willReturn("two")
    Perform(plugin).make(returning: Int.self) { performed += 1 }
    let number: Int = plugin.make()
    let text: String = plugin.make()
    let parsed: Int = plugin.parse("2")
    let parsedText: String = await plugin.parse("2")
    #expect(number == 1)
    #expect(text == "one")
    #expect(parsed == 2)
    #expect(parsedText == "two")
    #expect(performed == 1)
    Verify(plugin, 1).make(returning: Int.self)
    Verify(plugin, 1).make(returning: String.self)
    #expect(Calls(plugin).parse(returning: String.self, .any).lastArgument == "2")

    let macro = ReturnTypeOverloadsMacroMock()
    Given(macro).make(returning: String.self).willReturn("macro")
    let macroText: String = macro.make()
    #expect(macroText == "macro")
    Verify(macro, 0).make(returning: Int.self)
}

// MARK: - Noncopyable argument aggregates sharing a display name

struct EdgeCaseToken: ~Copyable {
    let raw: Int
}

@Mockable
protocol NoncopyableAggregatesPlugin {
    @MockNoncopyable func store(_ prefix: Int, token: consuming EdgeCaseToken) -> Int
    @MockNoncopyable static func store(_ prefix: Int, token: consuming EdgeCaseToken) -> Int
}

@Mockable(.macro)
private protocol NoncopyableAggregatesMacro {
    @MockNoncopyable func store(_ prefix: Int, token: consuming EdgeCaseToken) -> Int
    @MockNoncopyable static func store(_ prefix: Int, token: consuming EdgeCaseToken) -> Int
}

@Test private func `static and instance noncopyable aggregates are distinct`() {
    let plugin = NoncopyableAggregatesPluginMock()
    Given(plugin).store(.value(1), token: .matching { $0.raw == 2 }).willProduce { 3 }
    #expect(plugin.store(1, token: EdgeCaseToken(raw: 2)) == 3)
    Verify(plugin, 1).store(token: ())

    let macro = NoncopyableAggregatesMacroMock()
    Given(macro).store(.any, token: .any).willProduce { 4 }
    #expect(macro.store(5, token: EdgeCaseToken(raw: 6)) == 4)
    Verify(macro, 1).store(token: ())
}

// MARK: - Custom global actors

@globalActor
actor EdgeCaseDatabaseIsolation {
    static let shared = EdgeCaseDatabaseIsolation()
}

@EdgeCaseDatabaseIsolation
@Mockable
protocol CustomGlobalActorPlugin {
    var name: String { get set }
    func count() -> Int
}

@EdgeCaseDatabaseIsolation
@Mockable(.macro)
private protocol CustomGlobalActorMacro {
    var name: String { get set }
    func count() -> Int
}

@Test @EdgeCaseDatabaseIsolation private func `custom global actor mocks keep their isolation`() {
    let plugin = CustomGlobalActorPluginMock()
    Given(plugin).count().willReturn(1)
    Given(plugin).name(set: .any)
    let state = MockState(plugin).name(initial: "initial")
    plugin.name = "updated"
    #expect(plugin.count() == 1)
    #expect(state.value == "updated")
    Verify(plugin, 1).count()

    let macro = CustomGlobalActorMacroMock()
    Given(macro).count().willReturn(2)
    #expect(macro.count() == 2)
    Verify(macro, 1).count()
}

// MARK: - Protocol type aliases

@Mockable
protocol TypeAliasPlugin {
    typealias Identifier = String
    func load(_ id: Identifier) -> Int
}

@Mockable(.macro)
private protocol TypeAliasMacro {
    associatedtype Element
    typealias Pair = (Element, Element)
    func pair() -> Pair
}

@Test private func `protocol type aliases are inherited by the mock`() {
    let plugin = TypeAliasPluginMock()
    Given(plugin).load(.value("a")).willReturn(1)
    #expect(plugin.load("a") == 1)

    let macro = TypeAliasMacroMock<Int>()
    Given(macro).pair().willReturn((1, 2))
    #expect(macro.pair() == (1, 2))
}
