import Mocksmith
import MocksmithTesting
import Testing

@Mockable protocol ClashingPlugin {
    init()
    init(count: Count)
    var count: Count { get set }
    var checked: Int { get throws }
    var failure: Int { get throws(Error) }
    func find(_ parameter: Parameter, count: Count) -> Result
    func load(_ id: Int) async throws -> Result
    func check(_ id: Int) throws(Error)
    func reset()
    func visit(_ body: (Int) -> Void)
    func generic<Value>(_ value: Value) -> Value
    func packed<each Value>(_ value: repeat each Value)
    func preconditionFailure(_ message: String)
    func withoutActuallyEscaping(_ message: String)
    subscript(_ index: Int) -> Result { get set }
    subscript(checked index: Int) -> Int { get throws(Error) }
    static var shared: Int { get set }
    static func make(_ value: Int) throws -> Result
    @MockNoncopyable func inspect(_ value: consuming Count, id: Int) -> Int
}

@Mockable(.macro) private protocol ClashingMacro {
    init()
    init(count: Count)
    var count: Count { get set }
    var checked: Int { get throws }
    var failure: Int { get throws(Error) }
    func find(_ parameter: Parameter, count: Count) -> Result
    func load(_ id: Int) async throws -> Result
    func check(_ id: Int) throws(Error)
    func reset()
    func visit(_ body: (Int) -> Void)
    func generic<Value>(_ value: Value) -> Value
    func packed<each Value>(_ value: repeat each Value)
    func preconditionFailure(_ message: String)
    func withoutActuallyEscaping(_ message: String)
    subscript(_ index: Int) -> Result { get set }
    subscript(checked index: Int) -> Int { get throws(Error) }
    static var shared: Int { get set }
    static func make(_ value: Int) throws -> Result
}

@Test private func `types with the names of runtime types leave a plugin mock usable`() async throws {
    let mock = ClashingPluginMock(count: Count(value: 1))
    Given(mock).count.willReturn(Count(value: 2))
    Given(mock).checked.willReturn(3)
    Given(mock).failure.willThrow(.failed)
    Given(mock).find(.value(Parameter(value: 4)), count: .any).willReturn(Result(value: 5))
    Given(mock).load(.any).willReturn(Result(value: 6))
    Given(mock).check(.any).willThrow(.failed)
    Given(mock).generic(.value(7)).willReturn(8)
    Given(mock).preconditionFailure(.any)

    #expect(mock.count == Count(value: 2))
    #expect(try mock.checked == 3)
    #expect(throws: Error.failed) { try mock.failure }
    #expect(mock.find(Parameter(value: 4), count: Count()) == Result(value: 5))
    #expect(try await mock.load(1) == Result(value: 6))
    #expect(throws: Error.failed) { try mock.check(1) }
    #expect(mock.generic(7) == 8)
    mock.preconditionFailure("message")
    Verify(mock, 1).initializer(count: .value(Count(value: 1)))
    Verify(mock, 1).find(.any, count: .value(Count()))
    Verify(mock, 1).preconditionFailure(.value("message"))
    #expect(Calls(mock).load(.any).count == 1)
    Verify(ClashingPluginMock(defaults: .void), 1).initializer()
}

@Test private func `types with the names of runtime types leave a macro mock usable`() async throws {
    let mock = ClashingMacroMock(count: Count(value: 1))
    let state = MockState(mock).count(initial: Count(value: 2))
    Given(mock).failure.willThrow(.failed)
    Given(mock).find(.value(Parameter(value: 4)), count: .any).willReturn(Result(value: 5))
    Given(mock).load(.any).willReturn(Result(value: 6))
    Given(mock).preconditionFailure(.any)

    #expect(mock.count == state.value)
    #expect(throws: Error.failed) { try mock.failure }
    #expect(mock.find(Parameter(value: 4), count: Count()) == Result(value: 5))
    #expect(try await mock.load(1) == Result(value: 6))
    mock.preconditionFailure("message")
    Verify(mock, 1).initializer(count: .value(Count(value: 1)))
    Verify(mock, 1).preconditionFailure(.value("message"))
}

/// The test runner and Swift Testing's macros need the real `Never`, `Swift`, and `Void`, so
/// only a scope can hide them here.
private enum Scope {
    struct Mock {}
    struct Mocksmith {}
    struct Never {}
    struct Swift {}
    struct Void {}

    @Mockable(.macro) protocol Service {
        var checked: Int { get throws }
        func find(_ mock: Mock, _ swift: Swift) -> Int
        func reset()
        func load() async -> Never
    }
}

@Test private func `types that hide whole modules leave a nested mock usable`() async throws {
    let mock = Scope.ServiceMock()
    Given(mock).checked.willReturn(1)
    Given(mock).find(.any, .any).willReturn(2)
    Given(mock).reset()
    Given(mock).load().willReturn(Scope.Never())
    #expect(try mock.checked == 1)
    #expect(mock.find(Scope.Mock(), Scope.Swift()) == 2)
    mock.reset()
    _ = await mock.load()
    Verify(mock, 1).reset()
}

/// `Error` here is Swift's own, which a requirement can also throw by that name.
private enum SwiftErrorScope {
    typealias Error = Swift.Error

    @Mockable(.macro) protocol Service {
        init(_ value: @autoclosure () throws -> Int) throws(Error)
        func load() throws(Error) -> Int
    }
}

@Test private func `a requirement can throw the Error protocol of Swift`() throws {
    let mock = try SwiftErrorScope.ServiceMock(1)
    #expect(throws: MockError.self) { try mock.load() }
    Given(mock).load().willThrow(ClashingFailure())
    #expect(throws: ClashingFailure.self) { try mock.load() }
}

private struct ClashingFailure: Swift.Error {}
