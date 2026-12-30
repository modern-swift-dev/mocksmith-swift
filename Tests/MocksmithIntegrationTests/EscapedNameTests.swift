import Mocksmith
import MocksmithTesting
import Testing

// SwiftFormat removes backticks that these declarations need or keep on purpose.
// swiftformat:disable redundantBackticks opaqueGenericParameters
// swiftlint:disable generic_type_name

// MARK: - Raw identifiers as member and associated-type names

@Mockable
protocol RawMemberNamesPlugin {
    associatedtype `stored item`: Equatable
    associatedtype `Protocol`
    var `user name`: Int { get set }
    var `404`: `stored item` { get throws }
    var `say "hi"`: Int { get set }
    func `load the value`() -> Int
    func `load the value`(for key: Self.`stored item`, `with label` count: Int) -> `Protocol`
    func `quote "this"`(_ `the value`: Int, `"label"`: Int)
    func `convert, then return`<`a value, any`>(_ value: `a value, any`) async throws -> `a value, any`
    func `build a value`<`the result`>(_ count: Int) -> `the result`
    static func `make one`(_ value: Int) -> Int
    @MockNoncopyable func `take one`(`in order`: consuming EscapedNameToken, count: Int) -> Int
    subscript(`at index`: Int, other: Int) -> `stored item` { get set }
}

struct EscapedNameToken: ~Copyable {
    let raw: Int
}

@Mockable(.macro)
private protocol RawMemberNamesMacro {
    associatedtype `stored item`
    var `user name`: Int { get set }
    func `load the value`() -> `stored item`
    func `quote "this"`(_ value: Int)
}

@Test(.isolatedStaticMocks) private func `raw identifiers name methods and associated types`() async throws {
    let plugin = RawMemberNamesPluginMock<String, Bool>()
    Given(plugin).`load the value`().willReturn(1)
    Given(plugin).`load the value`(for: .value("a"), `with label`: .value(2)).willReturn(true)
    Given(plugin).`quote "this"`(.any, `"label"`: .any)
    Given(plugin).`convert, then return`(.value(3)).willReturn(4)
    Given(plugin).`build a value`(.value(5)).willReturn("five")
    Given(plugin).`take one`(`in order`: .any, count: .any).willAnswer { $0.raw + $1 }
    Given(RawMemberNamesPluginMock<String, Bool>.self).`make one`(.any).willReturn(6)
    #expect(plugin.`load the value`() == 1)
    #expect(plugin.`load the value`(for: "a", `with label`: 2))
    plugin.`quote "this"`(7, `"label"`: 8)
    #expect(try await plugin.`convert, then return`(3) == 4)
    let built: String = plugin.`build a value`(5)
    #expect(built == "five")
    #expect(plugin.`take one`(`in order`: EscapedNameToken(raw: 1), count: 2) == 3)
    #expect(RawMemberNamesPluginMock<String, Bool>.`make one`(0) == 6)
    Verify(plugin, 1).`load the value`()
    Verify(plugin, 1).`quote "this"`(.value(7), `"label"`: .value(8))
    Verify(plugin, 1).`build a value`(returning: String.self, .value(5))
    #expect(Calls(plugin).`quote "this"`(.any, `"label"`: .any).lastArgument?.`the value` == 7)

    let macro = RawMemberNamesMacroMock<Int>()
    Given(macro).`load the value`().willReturn(9)
    Given(macro).`quote "this"`(.any)
    #expect(macro.`load the value`() == 9)
    macro.`quote "this"`(10)
    Verify(macro, 1).`quote "this"`(.value(10))
}

@Test private func `raw identifiers name properties and subscript parameters`() throws {
    let plugin = RawMemberNamesPluginMock<String, Bool>()
    let name = MockState(plugin).`user name`(initial: 1)
    plugin.`user name` = 2
    #expect(name.value == 2)
    Given(plugin).`404`.willReturn("missing")
    #expect(try plugin.`404` == "missing")
    Given(plugin).`say "hi"`.willReturn(3)
    Given(plugin).`say "hi"`(set: .any)
    #expect(plugin.`say "hi"` == 3)
    plugin.`say "hi"` = 4
    Verify(plugin, 1).`say "hi"`(set: .value(4))
    Given(plugin).subscriptSet(`at index`: .any, other: .any, value: .any)
    plugin[5, 6] = "seven"
    Verify(plugin, 1).subscriptSet(`at index`: .value(5), other: .value(6), value: .value("seven"))

    let macro = RawMemberNamesMacroMock<Int>()
    Given(macro).`user name`(set: .any)
    macro.`user name` = 8
    Verify(macro, 1).`user name`(set: .value(8))
}

// MARK: - Protocol names that need backticks

@Mockable
protocol `Type` {
    func value() -> Int
    func copy() -> Self
}

@Mockable
protocol `The Weather Service` {
    static func shared() -> Int
    func value() -> Int
}

private enum EscapedNameScope {
    @Mockable(.macro)
    protocol `Protocol` {
        func value() -> Int
    }

    @Mockable(.macro)
    protocol `Nested Service` {
        func value() -> Int
    }
}

@Test private func `protocols whose name needs backticks get a valid mock name`() {
    let type = TypeMock()
    Given(type).value().willReturn(1)
    Given(type).copy().willReturn(type)
    #expect(type.copy().value() == 1)

    let raw = `The Weather ServiceMock`()
    Given(raw).value().willReturn(2)
    #expect(raw.value() == 2)

    let keyword = EscapedNameScope.ProtocolMock()
    Given(keyword).value().willReturn(3)
    #expect(keyword.value() == 3)

    let nested = EscapedNameScope.`Nested ServiceMock`()
    Given(nested).value().willReturn(4)
    #expect(nested.value() == 4)
}

// MARK: - Parents written with backticks on either side

protocol PlainParent {
    associatedtype Item
    var name: String { get }
    func plain() -> Item
}

protocol `QuotedParent` {
    func quoted() -> Int
}

protocol `Raw Parent` {
    func raw() -> Int
}

typealias `Raw Parents` = QuotedParent & `Raw Parent`

@Mockable
protocol EscapedParentsPlugin: `PlainParent`, QuotedParent, `Raw Parent` {
    associatedtype `Item`
    var `name`: String { get set }
}

@Mockable
protocol EscapedAliasPlugin: `Raw Parents` {}

@Test private func `parents are found whichever side uses backticks`() {
    let mock = EscapedParentsPluginMock<Int>()
    Given(mock).plain().willReturn(1)
    Given(mock).quoted().willReturn(2)
    Given(mock).raw().willReturn(3)
    let name = MockState(mock).name(initial: "a")
    mock.name = "b"
    #expect(mock.plain() == 1)
    #expect(mock.quoted() == 2)
    #expect(mock.raw() == 3)
    #expect(name.value == "b")

    let alias = EscapedAliasPluginMock()
    Given(alias).raw().willReturn(4)
    Given(alias).quoted().willReturn(5)
    #expect(alias.raw() == 4)
    #expect(alias.quoted() == 5)
}
