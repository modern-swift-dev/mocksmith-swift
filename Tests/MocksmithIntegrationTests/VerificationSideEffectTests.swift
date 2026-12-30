import Mocksmith
import MocksmithTesting
import Testing

private struct SideEffectToken: ~Copyable {
    let raw: Int
}

@Mockable(.macro) private protocol SideEffectService {
    init(seed: Int)
    init(generic seed: some Any)
    @MockNoncopyable init(token: consuming SideEffectToken)
    var value: Int { get set }
    @available(macOS 15, iOS 18, *) var availableValue: Int { get set }
    subscript(_ index: Int) -> Int { get set }
    subscript(key key: some Hashable) -> Int { get }
    func ping(_ value: Int)
    func generic(_ value: some Any)
    @MockNoncopyable func redeem(_ token: borrowing SideEffectToken)

    static var shared: Int { get set }
    static subscript(_ index: Int) -> Int { get }
    static func staticPing(_ value: Int)
    static func staticGeneric(_ value: some Any)
}

private final class Probe {}

/// One call and the in-order expectation that matches it.
private struct OrderedCall: Sendable {
    let member: String
    let call: @Sendable (SideEffectServiceMock) -> Void
    let expect: @Sendable (InOrder, SideEffectServiceMock) -> Void
}

private let orderedCalls: [OrderedCall] = [
    .init(member: "initializer", call: { _ in }, expect: { $0.expect($1).initializer(seed: .value(1)) }),
    .init(member: "property getter", call: { _ = $0.value }, expect: { $0.expect($1).value() }),
    .init(member: "property setter", call: { $0.value = 2 }, expect: { $0.expect($1).value(set: .value(2)) }),
    .init(member: "available getter", call: { _ = $0.availableValue }, expect: { $0.expect($1).availableValue() }),
    .init(member: "available setter", call: { $0.availableValue = 2 }, expect: { $0.expect($1).availableValue(set: .any) }),
    .init(member: "subscript getter", call: { _ = $0[1] }, expect: { $0.expect($1).subscriptGet(.value(1)) }),
    .init(member: "subscript setter", call: { $0[1] = 2 }, expect: { $0.expect($1).subscriptSet(.any, value: .value(2)) }),
    .init(member: "generic subscript", call: { _ = $0[key: "a"] }, expect: { $0.expect($1).subscriptGet(key: .value("a")) }),
    .init(member: "method", call: { $0.ping(1) }, expect: { $0.expect($1).ping(.value(1)) }),
    .init(member: "generic method", call: { $0.generic("a") }, expect: { $0.expect($1).generic(.value("a")) }),
    .init(member: "noncopyable method", call: { $0.redeem(SideEffectToken(raw: 1)) }, expect: { $0.expect($1).redeem() })
]

@Test(arguments: orderedCalls.indices)
private func `in-order verification releases the mock, the order, and captured objects`(index: Int) {
    let ordered = orderedCalls[index]
    weak var weakMock: SideEffectServiceMock?
    weak var weakOrder: InOrder?
    weak var weakProbe: Probe?
    do {
        let mock = SideEffectServiceMock(seed: 1, defaults: .void)
        let probe = Probe()
        weakMock = mock
        weakProbe = probe
        Given(mock).value.willReturn(1)
        Given(mock).availableValue.willReturn(1)
        Given(mock).subscriptGet(.any).willReturn(1)
        Given(mock).subscriptGet(key: Parameter<String>.any).willReturn(1)
        Perform(mock).ping(.any) { _ in withExtendedLifetime(probe) {} }

        ordered.call(mock)
        VerifyInOrder { order in
            weakOrder = order
            ordered.expect(order, mock)
        }
    }

    #expect(weakMock == nil, "\(ordered.member)")
    #expect(weakOrder == nil, "\(ordered.member)")
    #expect(weakProbe == nil, "\(ordered.member)")
}

@Test private func `in-order verification releases mocks verified by their other initializers`() {
    weak var weakGeneric: SideEffectServiceMock?
    weak var weakToken: SideEffectServiceMock?
    do {
        let generic = SideEffectServiceMock(generic: "seed")
        let token = SideEffectServiceMock(token: SideEffectToken(raw: 1))
        weakGeneric = generic
        weakToken = token
        VerifyInOrder { order in
            order.expect(generic).initializer(generic: .value("seed"))
            order.expect(token).initializer()
        }
    }

    #expect(weakGeneric == nil)
    #expect(weakToken == nil)
}

@Test(.isolatedStaticMocks) private func `in-order verification of static members releases the order`() {
    let mock = SideEffectServiceMock.self
    Given(mock).shared.willReturn(1)
    Given(mock).shared(set: .any)
    Given(mock).subscriptGet(.any).willReturn(1)
    Given(mock).staticPing(.any)
    Given(mock).staticGeneric(Parameter<Int>.any)
    _ = mock.shared
    mock.shared = 2
    _ = mock[1]
    mock.staticPing(1)
    mock.staticGeneric(1)

    let expectations: [(InOrder) -> Void] = [
        { $0.expect(mock).shared() },
        { $0.expect(mock).shared(set: .value(2)) },
        { $0.expect(mock).subscriptGet(.value(1)) },
        { $0.expect(mock).staticPing(.value(1)) },
        { $0.expect(mock).staticGeneric(.value(1)) }
    ]
    for (index, expectation) in expectations.enumerated() {
        weak var weakOrder: InOrder?
        VerifyInOrder { order in
            weakOrder = order
            expectation(order)
        }
        #expect(weakOrder == nil, "static expectation \(index)")
    }
}

// MARK: - Captors

@Mockable(.macro) private protocol SideEffectValidator {
    func isValid(_ value: Int) -> Bool
}

private func validatorMock() -> SideEffectValidatorMock {
    let validator = SideEffectValidatorMock()
    Given(validator).isValid(.any).willReturn(true)
    return validator
}

private func pingedMock() -> SideEffectServiceMock {
    let mock = SideEffectServiceMock(seed: 1, defaults: .void)
    mock.ping(7)
    return mock
}

@Test private func `a stub reached from a verification matcher captures nothing`() {
    let captor = ArgumentCaptor<Int>()
    let validator = validatorMock()
    Given(validator).isValid(.capturing(captor)).willReturn(true)

    Verify(pingedMock(), 1).ping(.matching { validator.isValid($0) })
    #expect(captor.values.isEmpty)

    let mock = pingedMock()
    VerifyInOrder { $0.expect(mock).ping(.matching { validator.isValid($0) }) }
    #expect(captor.values.isEmpty)
}

@Test private func `an action reached from a verification matcher captures nothing`() {
    let captor = ArgumentCaptor<Int>()
    let validator = validatorMock()
    Perform(validator).isValid(.capturing(captor)) { _ in }

    Verify(pingedMock(), 1).ping(.matching { validator.isValid($0) })

    #expect(captor.values.isEmpty)
}

@Test private func `call histories reached from a verification matcher capture nothing`() {
    let captor = ArgumentCaptor<Int>()
    let validator = validatorMock()
    _ = validator.isValid(7)

    Verify(pingedMock(), 1).ping(.matching { _ in Calls(validator).isValid(.capturing(captor)).count == 1 })
    Verify(pingedMock(), 1).ping(.value(7, by: { _, _ in Calls(validator).isValid(.capturing(captor)).count == 1 }))

    #expect(captor.values.isEmpty)
}

@Test private func `captors named in a successful verification record beside other matchers`() {
    let captor = ArgumentCaptor<Int>()
    let validator = validatorMock()
    let mock = SideEffectServiceMock(seed: 1, defaults: .void)
    mock[3] = 4
    mock[5] = 6

    Verify(mock, 2).subscriptSet(.matching { validator.isValid($0) }, value: .capturing(captor))
    #expect(captor.values == [4, 6])

    VerifyInOrder { $0.expect(mock).subscriptSet(.capturing(captor), value: .matching { validator.isValid($0) }) }
    #expect(captor.values == [4, 6, 3])
}
