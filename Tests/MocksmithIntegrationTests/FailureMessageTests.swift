import Mocksmith
import MocksmithTesting
import Testing

@Mockable(.macro) private protocol NamedMemberService {
    init(seed: Int, _ name: String)
    var `default`: Int { get throws }
    subscript(_ index: Int) -> Int { get throws }
    subscript(plain: String) -> Int { get throws }
    subscript(key key: Int, in section: Int) -> Int { get set }
    func fetch(id: Int) throws -> String
    func save(_ value: Int) throws
    func move(from start: Int, to end: Int) throws
    func `repeat`(in value: Int) throws
    func ping() throws
    func generic(_ value: some Any) throws
    @MockNoncopyable func redeem(_ token: consuming NamedMemberToken) throws
    static func make(count: Int) throws -> Int
}

private struct NamedMemberToken: ~Copyable {}

/// The message of a failed check that `verify` makes on `mock`.
private func failure(_ mock: NamedMemberServiceMock, _ verify: (NamedMemberServiceMock.Verify) -> Void) -> String? {
    var message: String?
    verify(mock.verification(count: 9) { message = $0.message })
    return message
}

@Test(.isolatedStaticMocks) private func `unstubbed errors name members as Swift does`() {
    let mock = NamedMemberServiceMock(seed: 1, "name")

    #expect(throws: MockError.unstubbed("fetch(id:)")) { try mock.fetch(id: 1) }
    #expect(throws: MockError.unstubbed("save(_:)")) { try mock.save(1) }
    #expect(throws: MockError.unstubbed("move(from:to:)")) { try mock.move(from: 1, to: 2) }
    #expect(throws: MockError.unstubbed("repeat(in:)")) { try mock.repeat(in: 1) }
    #expect(throws: MockError.unstubbed("ping")) { try mock.ping() }
    #expect(throws: MockError.unstubbed("generic(_:)")) { try mock.generic(1) }
    #expect(throws: MockError.unstubbed("redeem(_:)")) { try mock.redeem(NamedMemberToken()) }
    #expect(throws: MockError.unstubbed("make(count:)")) { try NamedMemberServiceMock.make(count: 1) }
    #expect(throws: MockError.unstubbed("default.get")) { try mock.default }
    #expect(throws: MockError.unstubbed("subscript(_:).get")) { try mock[1] }
    // A subscript parameter has a label only when it is written twice.
    #expect(throws: MockError.unstubbed("subscript(_:).get")) { try mock["plain"] }
}

@Test private func `verification failures name members as Swift does`() {
    let mock = NamedMemberServiceMock(seed: 1, "name")

    #expect(failure(mock) { $0.initializer(seed: .any, .any) } == "Expected exactly 9 times for init(seed:_:), got 1")
    #expect(failure(mock) { $0.move(from: .any, to: .any) } == "Expected exactly 9 times for move(from:to:), got 0")
    #expect(failure(mock) { $0.subscriptGet(key: .any, in: .any) } == "Expected exactly 9 times for subscript(key:in:).get, got 0")
    #expect(failure(mock) { $0.subscriptSet(key: .any, in: .any, value: .any) } == "Expected exactly 9 times for subscript(key:in:).set, got 0")
}

@Test private func `unverified interactions name members as Swift does`() {
    let mock = NamedMemberServiceMock(seed: 1, "name")
    try? mock.save(1)
    try? mock.save(2)

    withKnownIssue {
        VerifyNoMoreInteractions(mock)
    } matching: { issue in
        issue.comments.contains("Unverified interactions: init(seed:_:) ×1, save(_:) ×2")
    }
}

// MARK: - In-order failures

@Mockable(.macro) private protocol OrderedMessageService {
    func load()
    func save(_ value: Int)
    func save(_ value: String)
    func generic(_ value: some Any)
    static func save(_ value: Int)
}

private func orderedService(_ call: (OrderedMessageServiceMock) -> Void) -> OrderedMessageServiceMock {
    let mock = OrderedMessageServiceMock(defaults: .void)
    call(mock)
    return mock
}

private func orderFailure(_ mode: InOrderMode = .strict, _ expect: (InOrder) -> Void) -> String {
    let order = InOrder(mode: mode)
    expect(order)
    let result = order.verification()
    #expect(!result.success)
    return result.message
}

@Test private func `first in-order failure tells why nothing matched`() {
    let uncalled = orderedService { $0.load() }
    #expect(orderFailure { $0.expect(uncalled).save(.value(2)) }
        == "Expected first in-order invocation save(_:), but it was not called")

    let otherArguments = orderedService { $0.save(1); $0.save("a") }
    #expect(orderFailure { $0.expect(otherArguments).save(.value(2)) }
        == "Expected first in-order invocation save(_:), but it was only called with other arguments")

    let otherOverload = orderedService { $0.save("a") }
    #expect(orderFailure { $0.expect(otherOverload).save(.value(2)) }
        == "Expected first in-order invocation save(_:), but only a different overload or specialization was called")

    let otherSpecialization = orderedService { $0.generic(1) }
    #expect(orderFailure { $0.expect(otherSpecialization).generic(.value("a")) }
        == "Expected first in-order invocation generic(_:), but only a different overload or specialization was called")
}

@Test private func `first in-order failure ignores the same member of another mock`() {
    let uncalled = orderedService { _ in }
    let called = orderedService { $0.save(1) }

    #expect(orderFailure { $0.expect(uncalled).save(.value(1)); $0.expect(called).save(.value(1)) }
        == "Expected first in-order invocation save(_:), but it was not called")
}

@Test private func `strict in-order failure names the call that came instead`() {
    let otherArguments = orderedService { $0.load(); $0.save(1) }
    #expect(orderFailure { $0.expect(otherArguments).load(); $0.expect(otherArguments).save(.value(2)) }
        == "Expected save(_:) after load, got save(_:) with non-matching arguments")

    let otherOverload = orderedService { $0.load(); $0.save("a") }
    #expect(orderFailure { $0.expect(otherOverload).load(); $0.expect(otherOverload).save(.value(2)) }
        == "Expected save(_:) after load, got a different overload or specialization of save(_:)")

    let first = orderedService { $0.load() }
    let second = orderedService { $0.save(2) }
    #expect(orderFailure { $0.expect(first).load(); $0.expect(first).save(.value(2)); $0.expect(second).save(.any as Parameter<Int>) }
        == "Expected save(_:) after load, got save(_:) of another mock")
}

@Test private func `relaxed in-order failure tells why nothing matched`() {
    let uncalled = orderedService { $0.save(2); $0.load() }
    #expect(orderFailure(.relaxed) { $0.expect(uncalled).load(); $0.expect(uncalled).save(.value(2)) }
        == "Expected save(_:) after load, but it was not called after that")

    let otherArguments = orderedService { $0.load(); $0.save(1) }
    #expect(orderFailure(.relaxed) { $0.expect(otherArguments).load(); $0.expect(otherArguments).save(.value(2)) }
        == "Expected save(_:) after load, but it was only called with other arguments after that")

    let otherOverload = orderedService { $0.load(); $0.save("a") }
    #expect(orderFailure(.relaxed) { $0.expect(otherOverload).load(); $0.expect(otherOverload).save(.value(2)) }
        == "Expected save(_:) after load, but only a different overload or specialization was called after that")
}
