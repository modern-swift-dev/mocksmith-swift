import Mocksmith
import Testing

private enum StateFailure: Error, Equatable {
    case unavailable
}

@Test func `nonthrowing property state stores mutable values`() {
    let state = MockPropertyState<Int, Never>(initial: 1)

    #expect(state.value == 1)
    state.value = 2
    #expect(state.value == 2)
    state.succeed(with: 3)
    #expect(state.value == 3)
}

@Test func `throwing property state stores typed results`() throws {
    let state = MockPropertyState<Int, StateFailure>(initial: .failure(.unavailable))

    #expect(throws: StateFailure.unavailable) { try state.get() }
    state.succeed(with: 4)
    #expect(try state.get() == 4)
    state.fail(with: .unavailable)
    #expect(state.result == .failure(.unavailable))
}
