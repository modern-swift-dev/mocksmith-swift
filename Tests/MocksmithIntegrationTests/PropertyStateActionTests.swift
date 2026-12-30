import Mocksmith
import MocksmithTesting
import Testing

@Mockable(.macro) private protocol StatefulTokenService {
    var token: String { get set }
    var optionalToken: String? { get set }
    @available(macOS 15, iOS 18, *) var availableToken: String { get set }
    static var sharedToken: String { get set }
    @available(macOS 15, iOS 18, *) static var availableSharedToken: String { get set }
}

@MainActor @Mockable(.macro) private protocol MainActorTokenService {
    var token: String { get set }
}

private enum RegistrationOrder: CaseIterable {
    case stateFirst
    case actionFirst

    /// Connects a state and registers an action in this order.
    func register<State>(state: () -> State, action: () -> Void) -> State {
        switch self {
            case .stateFirst:
                let state = state()
                action()
                return state
            case .actionFirst:
                action()
                return state()
        }
    }
}

@Test(arguments: RegistrationOrder.allCases)
private func `assignment reaches the property, the state, and an any action`(order: RegistrationOrder) {
    let mock = StatefulTokenServiceMock()
    var seen: [String] = []
    let state = order.register(
        state: { MockState(mock).token(initial: "old") },
        action: { Perform(mock).token(set: .any) { seen.append($0) } }
    )

    mock.token = "new"

    #expect(mock.token == "new")
    #expect(state.value == "new")
    #expect(seen == ["new"])
    Verify(mock, 1).token(set: .value("new"))
}

@Test(arguments: RegistrationOrder.allCases)
private func `assignment reaches the property, the state, and a value action`(order: RegistrationOrder) {
    let mock = StatefulTokenServiceMock()
    var seen: [String] = []
    let state = order.register(
        state: { MockState(mock).token(initial: "old") },
        action: { Perform(mock).token(set: .value("new")) { seen.append($0) } }
    )

    mock.token = "new"
    #expect(mock.token == "new")
    #expect(state.value == "new")
    #expect(seen == ["new"])

    mock.token = "other"
    #expect(mock.token == "other")
    #expect(state.value == "other")
    #expect(seen == ["new"])
}

@Test(arguments: RegistrationOrder.allCases)
private func `optional and available properties update their state and run actions`(order: RegistrationOrder) {
    let mock = StatefulTokenServiceMock()
    var seen: [String?] = []
    let optional = order.register(
        state: { MockState(mock).optionalToken(initial: "old") },
        action: { Perform(mock).optionalToken(set: .any) { seen.append($0) } }
    )
    let available = order.register(
        state: { MockState(mock).availableToken(initial: "old") },
        action: { Perform(mock).availableToken(set: .any) { seen.append($0) } }
    )

    mock.optionalToken = nil
    mock.availableToken = "available"

    #expect(mock.optionalToken == nil)
    #expect(optional.value == nil)
    #expect(mock.availableToken == "available")
    #expect(available.value == "available")
    #expect(seen == [nil, "available"])
}

@Test(.isolatedStaticMocks, arguments: RegistrationOrder.allCases)
private func `static properties update their state and run actions`(order: RegistrationOrder) {
    var seen: [String] = []
    let shared = order.register(
        state: { MockState(StatefulTokenServiceMock.self).sharedToken(initial: "old") },
        action: { Perform(StatefulTokenServiceMock.self).sharedToken(set: .any) { seen.append($0) } }
    )
    let available = order.register(
        state: { MockState(StatefulTokenServiceMock.self).availableSharedToken(initial: "old") },
        action: { Perform(StatefulTokenServiceMock.self).availableSharedToken(set: .value("available")) { seen.append($0) } }
    )

    StatefulTokenServiceMock.sharedToken = "shared"
    StatefulTokenServiceMock.availableSharedToken = "available"

    #expect(StatefulTokenServiceMock.sharedToken == "shared")
    #expect(shared.value == "shared")
    #expect(StatefulTokenServiceMock.availableSharedToken == "available")
    #expect(available.value == "available")
    #expect(seen == ["shared", "available"])
}

@Test(arguments: RegistrationOrder.allCases) @MainActor
private func `main actor properties update their state and run actions`(order: RegistrationOrder) {
    let mock = MainActorTokenServiceMock()
    var seen: [String] = []
    let state = order.register(
        state: { MockState(mock).token(initial: "old") },
        action: { Perform(mock).token(set: .any) { seen.append($0) } }
    )

    mock.token = "new"

    #expect(mock.token == "new")
    #expect(state.value == "new")
    #expect(seen == ["new"])
}

@Test private func `an action observes the updated state`() {
    let mock = StatefulTokenServiceMock()
    let state = MockState(mock).token(initial: "old")
    var observed: [String] = []
    Perform(mock).token(set: .any) { _ in observed.append(state.value) }

    mock.token = "new"

    #expect(observed == ["new"])
}

@Test private func `resetting actions disconnects the state and removes the action`() {
    let mock = StatefulTokenServiceMock()
    let state = MockState(mock).token(initial: "old")
    var seen: [String] = []
    Perform(mock).token(set: .any) { seen.append($0) }

    resetMock(mock, scopes: [.actions])
    mock.token = "new"

    #expect(mock.token == "old")
    #expect(state.value == "old")
    #expect(seen.isEmpty)
}

@Test private func `a newer state replaces an older one`() {
    let mock = StatefulTokenServiceMock()
    let older = MockState(mock).token(initial: "older")
    var seen: [String] = []
    Perform(mock).token(set: .any) { seen.append($0) }
    let newer = MockState(mock).token(initial: "newer")

    mock.token = "new"

    #expect(older.value == "older")
    #expect(newer.value == "new")
    #expect(mock.token == "new")
    #expect(seen == ["new"])
}

@Test private func `without a state only the winning setter action runs`() {
    let mock = StatefulTokenServiceMock()
    var seen: [String] = []
    Given(mock).token.willReturn("stubbed")
    Perform(mock).token(set: .value("a")) { _ in seen.append("specific") }
    Perform(mock).token(set: .any) { _ in seen.append("older") }
    Perform(mock).token(set: .any) { _ in seen.append("newer") }

    mock.token = "a"
    mock.token = "b"

    #expect(seen == ["specific", "newer"])
    #expect(mock.token == "stubbed")
}
