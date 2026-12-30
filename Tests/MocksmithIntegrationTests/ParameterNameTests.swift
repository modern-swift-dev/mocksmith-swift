import Mocksmith
import MocksmithTesting
import Testing

// SwiftFormat removes the backticks that `inout` needs as a parameter name.
// swiftformat:disable redundantBackticks

struct ParameterNameToken: ~Copyable {
    let raw: Int
}

// MARK: - Unnamed parameters

@Mockable
protocol UnnamedParametersPlugin {
    init(_: Int, key _: String)
    func find(_: String) -> Int
    func store(_: Int, key _: String, argument0: Bool)
    func collect<each Value>(_: repeat each Value) -> Int
    func perform(_: () -> Void)
    @MockNoncopyable func consume(_: consuming ParameterNameToken, _: Int) -> Int
    subscript(_: Int) -> String { get set }
    subscript(_: Int, key _: String) -> Int { get }
}

@Mockable(.macro)
private protocol UnnamedParametersMacro {
    init(_: some Hashable)
    func store(_: Int, key _: String)
    subscript(_: Int) -> String { get set }
}

@Test private func `unnamed method parameters are matched and recorded`() {
    let plugin = UnnamedParametersPluginMock(1, key: "a")
    Given(plugin).find(.value("a")).willReturn(1)
    Given(plugin).store(.any, key: .any, argument0: .any)
    Given(plugin).collect(.value(1), .value("a")).willReturn(2)
    var performed = 0
    Perform(plugin).perform { action in action() }
    #expect(plugin.find("a") == 1)
    plugin.store(1, key: "b", argument0: true)
    #expect(plugin.collect(1, "a") == 2)
    plugin.perform { performed += 1 }
    #expect(performed == 1)
    Verify(plugin, 1).store(.value(1), key: .value("b"), argument0: .value(true))
    #expect(Calls(plugin).store(.any, key: .any, argument0: .any).lastArgument?.argument0 == true)

    let macro = UnnamedParametersMacroMock(1)
    Given(macro).store(.any, key: .any)
    macro.store(2, key: "c")
    Verify(macro, 1).store(.value(2), key: .value("c"))
}

@Test private func `unnamed initializer parameters are verified`() {
    let plugin = UnnamedParametersPluginMock(1, key: "a")
    Verify(plugin, 1).initializer(.value(1), key: .value("a"))
    let configured = UnnamedParametersPluginMock(2, key: "b") { Given($0).find(.any).willReturn(3) }
    #expect(configured.find("") == 3)
    Verify(configured, 1).initializer(.value(2), key: .value("b"))
    let relaxed = UnnamedParametersPluginMock(3, key: "c", defaults: .void)
    relaxed.store(1, key: "", argument0: false)
    Verify(relaxed, 1).initializer(.value(3), key: .value("c"))

    Verify(UnnamedParametersMacroMock(4), 1).initializer(.value(4))
}

@Test private func `unnamed subscript parameters are matched and recorded`() {
    let plugin = UnnamedParametersPluginMock(1, key: "a")
    Given(plugin).subscriptGet(.value(1)).willReturn("one")
    Given(plugin).subscriptSet(.any, value: .any)
    Given(plugin).subscriptGet(.value(2), key: .value("b")).willReturn(3)
    #expect(plugin[1] == "one")
    #expect(plugin[2, key: "b"] == 3)
    plugin[4] = "four"
    Verify(plugin, 1).subscriptSet(.value(4), value: .value("four"))

    let macro = UnnamedParametersMacroMock(1)
    Given(macro).subscriptSet(.any, value: .any)
    macro[5] = "five"
    Verify(macro, 1).subscriptSet(.value(5), value: .value("five"))
}

@Test private func `unnamed noncopyable parameters are matched`() {
    let plugin = UnnamedParametersPluginMock(1, key: "a")
    Given(plugin).consume(.matching { $0.raw == 7 }, .value(1)).willProduce { 8 }
    #expect(plugin.consume(ParameterNameToken(raw: 7), 1) == 8)
    Verify(plugin, 1).consume()
}

// MARK: - Keywords as a parameter's only name

@Mockable
protocol KeywordParametersPlugin {
    init(for: Int, where: String)
    init(in: some Hashable)
    func find(in: String) -> Int
    func move(from: Int, in: Int, for: String) -> Int
    func each(while: () -> Bool)
    func own(self: Int)
    func pass(`inout`: Int, init: Int) -> Int
    func log(default: @autoclosure () -> String, repeat: Int...)
    @MockNoncopyable func take(for: consuming ParameterNameToken, in: Int) -> Int
    @MockNoncopyable func take(if: consuming ParameterNameToken) -> Int
    subscript(in: Int) -> Int { get }
    subscript(default: Int, for: String) -> Int { get set }
}

@Mockable(.macro)
private protocol KeywordParametersMacro {
    init(for: Int)
    func move(from: Int, in: Int, for: String) -> Int
    @MockNoncopyable func take(for: consuming ParameterNameToken, in: Int) -> Int
    subscript(default: Int) -> Int { get set }
}

@Test private func `keywords name method parameters`() {
    let plugin = KeywordParametersPluginMock(for: 1, where: "a")
    Given(plugin).find(in: .value("a")).willReturn(1)
    Given(plugin).move(from: .any, in: .any, for: .any).willAnswer { $0 + $1 + $2.count }
    Given(plugin).own(self: .any)
    Given(plugin).log(default: .any, repeat: .any)
    #expect(plugin.find(in: "a") == 1)
    #expect(plugin.move(from: 1, in: 2, for: "abc") == 6)
    plugin.own(self: 9)
    plugin.log(default: "d", repeat: 1, 2)
    Verify(plugin, 1).move(from: .value(1), in: .value(2), for: .value("abc"))
    Verify(plugin, 1).own(self: .value(9))
    Given(plugin).pass(`inout`: .any, init: .value(3)).willAnswer { $0 + $1 }
    #expect(plugin.pass(`inout`: 1, init: 3) == 4)
    Verify(plugin, 1).log(default: .value("d"), repeat: .value([1, 2]))
    #expect(Calls(plugin).move(from: .any, in: .any, for: .any).lastArgument?.in == 2)
    var condition = false
    Perform(plugin).each { body in condition = body() }
    plugin.each { true }
    #expect(condition)

    let macro = KeywordParametersMacroMock(for: 1)
    Given(macro).move(from: .any, in: .value(2), for: .any).willReturn(3)
    #expect(macro.move(from: 1, in: 2, for: "") == 3)
    Verify(macro, 1).initializer(for: .value(1))
}

@Test private func `keywords name initializer and subscript parameters`() {
    let plugin = KeywordParametersPluginMock(for: 1, where: "a")
    Verify(plugin, 1).initializer(for: .value(1), where: .value("a"))
    Verify(KeywordParametersPluginMock(in: true), 1).initializer(in: .value(true))
    Given(plugin).subscriptGet(in: .value(1)).willReturn(2)
    Given(plugin).subscriptSet(default: .any, for: .any, value: .any)
    #expect(plugin[1] == 2)
    plugin[3, "b"] = 4
    Verify(plugin, 1).subscriptSet(default: .value(3), for: .value("b"), value: .value(4))

    let macro = KeywordParametersMacroMock(for: 1)
    Given(macro).subscriptGet(default: .any).willReturn(5)
    #expect(macro[0] == 5)
}

@Test private func `keywords name noncopyable parameters`() {
    let plugin = KeywordParametersPluginMock(for: 1, where: "a")
    Given(plugin).take(for: .matching { $0.raw == 1 }, in: .value(2)).willProduce { 3 }
    Given(plugin).take(if: .any).willProduce { 4 }
    #expect(plugin.take(for: ParameterNameToken(raw: 1), in: 2) == 3)
    #expect(plugin.take(if: ParameterNameToken(raw: 1)) == 4)
    Verify(plugin, 1).take(for: (), in: ())
    Verify(plugin, 1).take(if: ())

    let macro = KeywordParametersMacroMock(for: 1)
    Given(macro).take(for: .any, in: .any).willAnswer { $0.raw + $1 }
    #expect(macro.take(for: ParameterNameToken(raw: 5), in: 6) == 11)
}

// MARK: - Repeated local names

@Mockable
protocol RepeatedParameterNamesPlugin {
    init(a x: Int, b x: String)
    func move(a x: Int, b x: Int) -> Int
    func run(a x: Int, first body: () -> Int, second body: () -> Int) -> Int
    @MockNoncopyable func take(a x: consuming ParameterNameToken, a x: Int) -> Int
    subscript(a x: Int, b x: Int) -> Int { get set }
}

@Mockable(.macro)
private protocol RepeatedParameterNamesMacro {
    func move(a x: Int, b x: Int) -> Int
}

@Test private func `parameters that share a local name are kept apart`() {
    let plugin = RepeatedParameterNamesPluginMock(a: 1, b: "b")
    Verify(plugin, 1).initializer(a: .value(1), b: .value("b"))
    Given(plugin).move(a: .value(1), b: .value(2)).willReturn(3)
    Given(plugin).run(a: .any).willAnswer { $0 + $1() * $2() }
    Given(plugin).take(a: .any, a: .value(6)).willProduce { 7 }
    Given(plugin).subscriptSet(a: .any, b: .any, value: .any)
    #expect(plugin.move(a: 1, b: 2) == 3)
    #expect(plugin.run(a: 1, first: { 2 }, second: { 3 }) == 7)
    #expect(plugin.take(a: ParameterNameToken(raw: 5), a: 6) == 7)
    plugin[a: 1, b: 2] = 3
    Verify(plugin, 1).move(a: .value(1), b: .value(2))
    Verify(plugin, 1).take(a: (), a: ())
    Verify(plugin, 1).subscriptSet(a: .value(1), b: .value(2), value: .value(3))

    let macro = RepeatedParameterNamesMacroMock()
    Given(macro).move(a: .value(1), b: .value(2)).willReturn(4)
    #expect(macro.move(a: 1, b: 2) == 4)
}

// MARK: - A subscript parameter named like the setter's value

@Mockable
protocol NewValueSubscriptPlugin {
    subscript(newValue: Int) -> Int { get set }
    subscript(key: String, newValue: Int) -> Int { get set }
}

@Mockable(.macro)
private protocol NewValueSubscriptMacro {
    subscript(newValue: Int) -> Int { get set }
}

@Test private func `settable subscripts accept a parameter named newValue`() {
    let plugin = NewValueSubscriptPluginMock()
    Given(plugin).subscriptGet(newValue: .value(1)).willReturn(2)
    Given(plugin).subscriptSet(newValue: .any, value: .any)
    Given(plugin).subscriptSet(key: .any, newValue: .any, value: .any)
    #expect(plugin[1] == 2)
    plugin[3] = 4
    plugin["a", 5] = 6
    Verify(plugin, 1).subscriptSet(newValue: .value(3), value: .value(4))
    Verify(plugin, 1).subscriptSet(key: .value("a"), newValue: .value(5), value: .value(6))

    let macro = NewValueSubscriptMacroMock()
    Given(macro).subscriptSet(newValue: .any, value: .any)
    macro[7] = 8
    Verify(macro, 1).subscriptSet(newValue: .value(7), value: .value(8))
}
