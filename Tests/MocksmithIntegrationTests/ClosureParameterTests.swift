import Mocksmith
import MocksmithTesting
import Testing

typealias ClosureParameterHandler = (Int) -> Void

enum ClosureParameterFailure: Error, Equatable {
    case code(Int)
}

private func fail(_ code: Int) throws -> Int {
    throw ClosureParameterFailure.code(code)
}

private func failLater(_ code: Int) async throws -> Int {
    throw ClosureParameterFailure.code(code)
}

// MARK: - Escaping callbacks

@Mockable
protocol EscapingCallbacksPlugin {
    func fetch(completion: @escaping (Int) -> Void)
    func fetch(key: String, aliased: @escaping ClosureParameterHandler) -> Int
    func fetch(sendable: @escaping @Sendable (Int) -> Void) async throws
    func observe(_ callback: @escaping (Int) -> Void, while condition: () -> Bool)
    static func shared(completion: @escaping (Int) -> Void)
    var handler: (Int) -> Void { get set }
    var aliasedHandler: ClosureParameterHandler { get set }
    subscript(callback: @escaping (Int) -> Void) -> Int { get }
    subscript(key: String) -> ClosureParameterHandler { get set }
}

@Mockable(.macro)
private protocol EscapingCallbacksMacro {
    func fetch(completion: @escaping (Int) -> Void)
    func fetch(key: String, aliased: @escaping ClosureParameterHandler) -> Int
}

@Test private func `escaping callbacks are stored from actions and completed later`() async throws {
    var stored: [ClosureParameterHandler] = []
    var received: [Int] = []
    let plugin = EscapingCallbacksPluginMock()
    Perform(plugin).fetch(completion: .any) { stored.append($0) }
    Given(plugin).fetch(key: .any, aliased: .any).willReturn(1)
    Perform(plugin).fetch(key: .any, aliased: .any) { _, callback in stored.append(callback) }
    Given(plugin).fetch(sendable: .any).willSucceed()
    Perform(plugin).fetch(sendable: .any) { stored.append($0) }
    Given(plugin).observe(.any)
    Perform(plugin).observe(.any) { callback, condition in
        if condition() {
            stored.append(callback)
        }
    }

    plugin.fetch(completion: { received.append($0) })
    _ = plugin.fetch(key: "a") { received.append($0 * 10) }
    try await plugin.fetch(sendable: { _ in })
    plugin.observe {
        received.append($0 * 100)
    } while: {
        true
    }
    #expect(received.isEmpty)
    #expect(stored.count == 4)
    stored.forEach { $0(2) }
    #expect(received == [2, 20, 200])

    let macro = EscapingCallbacksMacroMock()
    Perform(macro).fetch(completion: .any) { stored.append($0) }
    macro.fetch { received.append($0) }
    stored.last?(3)
    #expect(received.last == 3)
}

@Test private func `escaping callbacks are stored from answers and completed later`() async throws {
    var stored: [ClosureParameterHandler] = []
    var received: [Int] = []
    let plugin = EscapingCallbacksPluginMock()
    Given(plugin).fetch(key: .any, aliased: .any).willAnswer { _, callback in
        stored.append(callback)
        return 1
    }
    Given(plugin).fetch(sendable: .any).willAnswer { callback in
        Task { callback(5) }
    }
    Given(plugin).subscriptGet(callback: .any).willAnswer { callback in
        stored.append(callback)
        return 2
    }
    #expect(plugin.fetch(key: "a") { received.append($0) } == 1)
    #expect(plugin[{ received.append($0 * 10) }] == 2)
    stored.forEach { $0(3) }
    #expect(received == [3, 30])
    let (values, continuation) = AsyncStream<Int>.makeStream()
    try await plugin.fetch(sendable: { continuation.yield($0) })
    #expect(await values.first { _ in true } == 5)

    let macro = EscapingCallbacksMacroMock()
    Given(macro).fetch(key: .any, aliased: .any).willAnswer { _, callback in
        stored.append(callback)
        return 4
    }
    #expect(macro.fetch(key: "a") { received.append($0) } == 4)
    stored.last?(6)
    #expect(received.last == 6)
}

@Test(.isolatedStaticMocks) private func `escaping callbacks are stored from static actions`() {
    var stored: ClosureParameterHandler?
    var received = 0
    Perform(EscapingCallbacksPluginMock.self).shared(completion: .any) { stored = $0 }
    EscapingCallbacksPluginMock.shared { received = $0 }
    stored?(7)
    #expect(received == 7)
}

@Test private func `closures assigned to a setter are stored from actions`() {
    var stored: [ClosureParameterHandler] = []
    var received: [Int] = []
    let plugin = EscapingCallbacksPluginMock()
    Perform(plugin).handler(set: .any) { stored.append($0) }
    Perform(plugin).aliasedHandler(set: .any) { stored.append($0) }
    Perform(plugin).subscriptSet(key: .any, value: .any) { _, value in stored.append(value) }
    plugin.handler = { received.append($0) }
    plugin.aliasedHandler = { received.append($0 * 10) }
    plugin["a"] = { received.append($0 * 100) }
    stored.forEach { $0(1) }
    #expect(received == [1, 10, 100])
}

// MARK: - Specifiers and variadics

@Mockable
protocol ClosureSpecifiersPlugin {
    init(_ callbacks: (() -> Int)...)
    init(replacing callback: inout () -> Int)
    func run(all callbacks: (() -> Int)...) -> Int
    func run(aliased callbacks: ClosureParameterHandler...)
    func replace(_ callback: inout () -> Int) -> Int
    func send(_ callback: sending () -> Int) -> Int
    func borrow(_ callback: borrowing () -> Int, twice: borrowing @Sendable () -> Int) -> Int
    func keep(_ callback: borrowing @escaping () -> Int, count: Int) -> Int
    subscript(callbacks: (() -> Int)...) -> Int { get }
}

@Mockable(.macro)
private protocol ClosureSpecifiersMacro {
    func run(all callbacks: (() -> Int)...) -> Int
    func replace(_ callback: inout () -> Int) -> Int
    func send(_ callback: sending () -> Int) -> Int
    func borrow(_ callback: borrowing () -> Int) -> Int
}

@Test private func `variadic and inout closures are recorded`() {
    var stored: [() -> Int] = []
    let plugin = ClosureSpecifiersPluginMock({ 1 }, { 2 })
    #expect(Calls(plugin).initializer(.any).lastArgument?.map { $0() } == [1, 2])
    Given(plugin).run(all: .any).willAnswer { callbacks in callbacks.reduce(0) { $0 + $1() } }
    Given(plugin).run(aliased: .any)
    Given(plugin).replace(.any).willAnswer { $0() }
    Perform(plugin).replace(.any) { stored.append($0) }
    Given(plugin).subscriptGet(callbacks: .any).willAnswer { $0.count }
    var callback = { 5 }
    #expect(plugin.run(all: { 3 }, { 4 }) == 7)
    plugin.run(aliased: { _ in }, { _ in })
    #expect(plugin.replace(&callback) == 5)
    #expect(stored.first?() == 5)
    #expect(plugin[{ 1 }, { 2 }, { 3 }] == 3)
    #expect(Calls(plugin).run(aliased: .any).lastArgument?.count == 2)
    #expect(Calls(ClosureSpecifiersPluginMock(replacing: &callback)).initializer(replacing: .any).lastArgument?() == 5)

    let macro = ClosureSpecifiersMacroMock()
    Given(macro).run(all: .any).willAnswer { $0.count }
    Given(macro).replace(.any).willReturn(6)
    #expect(macro.run(all: { 1 }) == 1)
    #expect(macro.replace(&callback) == 6)
}

@Test private func `sending and borrowing closures are forwarded`() {
    let plugin = ClosureSpecifiersPluginMock()
    Given(plugin).send().willAnswer { $0() }
    Given(plugin).borrow().willAnswer { $0() + $1() }
    Given(plugin).keep(.any, count: .value(2)).willAnswer { $0() * $1 }
    #expect(plugin.send { 1 } == 1)
    #expect(plugin.borrow {
        2
    } twice: {
        3
    } == 5)
    #expect(plugin.keep({ 4 }, count: 2) == 8)

    let macro = ClosureSpecifiersMacroMock()
    Given(macro).send().willAnswer { $0() }
    Given(macro).borrow().willAnswer { $0() }
    #expect(macro.send { 6 } == 6)
    #expect(macro.borrow { 7 } == 7)
}

// MARK: - Autoclosure effects

@Mockable
protocol AutoclosureEffectsPlugin {
    init(throwing value: @autoclosure () throws -> Int) throws
    init(waiting value: @autoclosure () async -> Int, count: Int) async
    init(both value: @autoclosure () async throws -> Int) async throws
    init(typed value: @autoclosure () throws(ClosureParameterFailure) -> Int) throws(ClosureParameterFailure)
    init(untyped value: @autoclosure () throws -> Int, count: Int) throws(ClosureParameterFailure)
    init(contained value: @autoclosure () throws -> Int)
    func evaluate(_ value: @autoclosure () throws -> Int) rethrows -> Int
    func evaluate(_ value: @autoclosure () async throws -> Int, label: String) async rethrows -> Int
    func combine(_ value: @autoclosure () throws -> Int, then body: (Int) throws -> Int) rethrows -> Int
}

@Mockable(.macro)
private protocol AutoclosureEffectsMacro {
    init(throwing value: @autoclosure () throws -> Int) throws
    init(both value: @autoclosure () async throws -> Int) async throws
    func evaluate(_ value: @autoclosure () throws -> Int) rethrows -> Int
}

@Test private func `throwing and async autoclosures are evaluated by initializers`() async throws {
    try Verify(AutoclosureEffectsPluginMock(throwing: 1), 1).initializer(throwing: .value(1))
    await Verify(AutoclosureEffectsPluginMock(waiting: 2, count: 3), 1).initializer(waiting: .value(2), count: .value(3))
    try await Verify(AutoclosureEffectsPluginMock(both: 4), 1).initializer(both: .value(4))
    try Verify(AutoclosureEffectsPluginMock(typed: 5), 1).initializer(typed: .value(5))
    try Verify(AutoclosureEffectsPluginMock(untyped: 6, count: 7), 1).initializer(untyped: .value(6), count: .value(7))
    Verify(AutoclosureEffectsPluginMock(contained: 8), 1).initializer(contained: .value(8))
    let configured = try AutoclosureEffectsPluginMock(throwing: 9) { Given($0).evaluate(.any).willReturn(10) }
    #expect(configured.evaluate(0) == 10)

    #expect(throws: ClosureParameterFailure.code(1)) { try AutoclosureEffectsPluginMock(throwing: fail(1)) }
    #expect(throws: ClosureParameterFailure.code(2)) { try AutoclosureEffectsPluginMock(throwing: fail(2), defaults: .void) }
    await #expect(throws: ClosureParameterFailure.code(3)) { try await AutoclosureEffectsPluginMock(both: await failLater(3)) }
    #expect(throws: ClosureParameterFailure.code(4)) { try AutoclosureEffectsPluginMock(untyped: fail(4), count: 0) }

    try Verify(AutoclosureEffectsMacroMock(throwing: 1), 1).initializer(throwing: .value(1))
    await #expect(throws: ClosureParameterFailure.code(5)) { try await AutoclosureEffectsMacroMock(both: await failLater(5)) }
}

@Test private func `rethrows mocks rethrow an autoclosure's error`() async throws {
    let plugin = AutoclosureEffectsPluginMock(contained: 0)
    Given(plugin).evaluate(.any).willReturn(1)
    Given(plugin).evaluate(.any, label: .any).willReturn(2)
    Given(plugin).combine(.any).willReturn(3)
    Perform(plugin).combine(.any) { value, body in #expect(throws: Never.self) { try body(value) } }
    #expect(plugin.evaluate(3) == 1)
    #expect(throws: ClosureParameterFailure.code(6)) { try plugin.evaluate(fail(6)) }
    #expect(await plugin.evaluate(4, label: "a") == 2)
    await #expect(throws: ClosureParameterFailure.code(7)) { try await plugin.evaluate(await failLater(7), label: "b") }
    #expect(throws: ClosureParameterFailure.code(8)) { try plugin.combine(fail(8), then: { $0 }) }
    #expect(plugin.combine(5, then: { $0 }) == 3)
    Verify(plugin, 1).evaluate(.value(3))
    Verify(plugin, 1).evaluate(.any, label: .any)

    let macro = try AutoclosureEffectsMacroMock(throwing: 0)
    Given(macro).evaluate(.any).willReturn(9)
    #expect(throws: ClosureParameterFailure.code(9)) { try macro.evaluate(fail(9)) }
    #expect(macro.evaluate(1) == 9)
}
