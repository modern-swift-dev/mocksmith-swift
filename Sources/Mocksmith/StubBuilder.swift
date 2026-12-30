private extension StubOutcome {
    init(result: Result<Output, some Error>) {
        switch result {
            case let .success(output): self = .returning(output)
            case let .failure(failure): self = .throwing(failure)
        }
    }
}

/// Builder used only by retained async requirements.
public struct _MocksmithAsyncReturnStub<Arguments, Ephemeral, Output, Answer> {
    private let apply: ([StubOutcome<Arguments, Ephemeral, Output>]) -> _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    private let member: String

    /// Used by generated mocks.
    public init(
        member: String,
        apply: @escaping ([StubOutcome<Arguments, Ephemeral, Output>]) -> _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.member = member
        self.apply = apply
        answerOutcome = answer
    }

    /// Returns the values in order. The last outcome of the sequence repeats.
    @discardableResult public func willReturn(_ value: Output, _ values: Output...) -> _MocksmithAsyncReturnSequence<Arguments, Ephemeral, Output, Answer> {
        .init(registration: apply(([value] + values).map(StubOutcome.returning)), answer: answerOutcome, member: member)
    }

    /// Lets the call succeed.
    @discardableResult public func willSucceed() -> _MocksmithAsyncReturnSequence<Arguments, Ephemeral, Output, Answer> where Output == Void {
        .init(registration: apply([.returning(())]), answer: answerOutcome, member: member)
    }

    /// Computes the outcome of each call from its arguments.
    @discardableResult public func willAnswer(_ answer: Answer) -> _MocksmithAsyncReturnSequence<Arguments, Ephemeral, Output, Answer> {
        .init(registration: apply([answerOutcome(answer)]), answer: answerOutcome, member: member)
    }

    /// Suspends calls until the returned sequence's `control` resumes them.
    @discardableResult public func willSuspend(
        cancellation: PendingCancellationPolicy<Never> = .ignore
    ) -> _MocksmithPendingSequence<Arguments, Ephemeral, Output, Answer> {
        let pending = PendingCall<Arguments, Output, Never>(member: member)
        let registration = apply([.suspending(on: pending, cancellation: cancellation)])
        return .init(pending: pending, registration: registration, answer: answerOutcome, member: member)
    }
}

/// Appends outcomes to a stub of an `async` requirement that doesn't throw.
public struct _MocksmithAsyncReturnSequence<Arguments, Ephemeral, Output, Answer> {
    private let registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    private let member: String

    /// Used by generated mocks.
    public init(
        registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>,
        member: String
    ) {
        self.registration = registration
        answerOutcome = answer
        self.member = member
    }

    /// Appends values to return, in order.
    @discardableResult public func thenReturn(_ value: Output, _ values: Output...) -> Self {
        registration.append(([value] + values).map(StubOutcome.returning))
        return self
    }

    /// Appends a successful outcome.
    @discardableResult public func thenSucceed() -> Self where Output == Void {
        registration.append([.returning(())])
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }

    /// Appends suspended calls, resumed through the returned sequence's `control`.
    @discardableResult public func thenSuspend(
        cancellation: PendingCancellationPolicy<Never> = .ignore
    ) -> _MocksmithPendingSequence<Arguments, Ephemeral, Output, Answer> {
        let pending = PendingCall<Arguments, Output, Never>(member: member)
        registration.append([.suspending(on: pending, cancellation: cancellation)])
        return .init(pending: pending, registration: registration, answer: answerOutcome, member: member)
    }
}

/// A sequence handle that forwards control operations to its pending call.
public struct _MocksmithPendingSequence<Arguments, Ephemeral, Output, Answer>: Sendable {
    private let pending: PendingCall<Arguments, Output, Never>
    private let registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    // Sound: the answer mapping is a stateless generated conversion and shares no state across tasks.
    private nonisolated(unsafe) let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    private let member: String

    /// Used by generated mocks.
    public init(
        pending: PendingCall<Arguments, Output, Never>,
        registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>,
        member: String
    ) {
        self.pending = pending
        self.registration = registration
        answerOutcome = answer
        self.member = member
    }

    /// The type-safe controller for invocations suspended by this sequence.
    public var control: PendingCall<Arguments, Output, Never> {
        pending
    }

    /// Appends values to return, in order.
    @discardableResult public func thenReturn(_ value: Output, _ values: Output...) -> Self {
        registration.append(([value] + values).map(StubOutcome.returning)); return self
    }

    /// Appends a successful outcome.
    @discardableResult public func thenSucceed() -> Self where Output == Void {
        registration.append([.returning(())]); return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)]); return self
    }

    /// Appends suspended calls, resumed through the returned sequence's `control`.
    @discardableResult public func thenSuspend(
        cancellation: PendingCancellationPolicy<Never> = .ignore
    ) -> _MocksmithPendingSequence<Arguments, Ephemeral, Output, Answer> {
        let pending = PendingCall<Arguments, Output, Never>(member: member)
        registration.append([.suspending(on: pending, cancellation: cancellation)])
        return .init(pending: pending, registration: registration, answer: answerOutcome, member: member)
    }
}

/// Builder used only by retained async throwing requirements.
public struct _MocksmithAsyncThrowingReturnStub<Arguments, Ephemeral, Output, Failure: Error, Answer> {
    private let apply: ([StubOutcome<Arguments, Ephemeral, Output>])
        -> _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    private let member: String

    /// Used by generated mocks.
    public init(
        member: String,
        apply: @escaping ([StubOutcome<Arguments, Ephemeral, Output>])
            -> _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.member = member
        self.apply = apply
        answerOutcome = answer
    }

    /// Returns the values in order. The last outcome of the sequence repeats.
    @discardableResult public func willReturn(_ value: Output, _ values: Output...) -> _MocksmithAsyncThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        makeSequence(apply(([value] + values).map(StubOutcome.returning)))
    }

    /// Lets the call succeed.
    @discardableResult public func willSucceed() -> _MocksmithAsyncThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> where Output == Void {
        makeSequence(apply([.returning(())]))
    }

    /// Throws the errors in order. The last outcome of the sequence repeats.
    @discardableResult public func willThrow(_ error: Failure, _ errors: Failure...) -> _MocksmithAsyncThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        makeSequence(apply(([error] + errors).map(StubOutcome.throwing)))
    }

    /// Returns or throws each result in order. The last outcome of the sequence repeats.
    @discardableResult public func willResolve(
        _ result: Result<Output, Failure>, _ results: Result<Output, Failure>...
    ) -> _MocksmithAsyncThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        makeSequence(apply(([result] + results).map(StubOutcome.init(result:))))
    }

    /// Computes the outcome of each call from its arguments.
    @discardableResult public func willAnswer(_ answer: Answer) -> _MocksmithAsyncThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        makeSequence(apply([answerOutcome(answer)]))
    }

    /// Suspends calls until the returned sequence's `control` resumes them.
    @discardableResult public func willSuspend(
        cancellation: PendingCancellationPolicy<Failure> = .ignore
    ) -> _MocksmithThrowingPendingSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        let pending = PendingCall<Arguments, Output, Failure>(member: member)
        let registration = apply([.suspending(on: pending, cancellation: cancellation)])
        return .init(
            pending: pending,
            registration: registration,
            answer: answerOutcome,
            member: member
        )
    }

    private func makeSequence(
        _ registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    ) -> _MocksmithAsyncThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        .init(registration: registration, answer: answerOutcome, member: member)
    }
}

/// Appends outcomes to a stub of an `async throws` requirement.
public struct _MocksmithAsyncThrowingReturnSequence<Arguments, Ephemeral, Output, Failure: Error, Answer> {
    private let registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    private let member: String

    /// Used by generated mocks.
    public init(
        registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>,
        member: String
    ) {
        self.registration = registration
        answerOutcome = answer
        self.member = member
    }

    /// Appends values to return, in order.
    @discardableResult public func thenReturn(_ value: Output, _ values: Output...) -> Self {
        registration.append(([value] + values).map(StubOutcome.returning))
        return self
    }

    /// Appends a successful outcome.
    @discardableResult public func thenSucceed() -> Self where Output == Void {
        registration.append([.returning(())])
        return self
    }

    /// Appends errors to throw, in order.
    @discardableResult public func thenThrow(_ error: Failure, _ errors: Failure...) -> Self {
        registration.append(([error] + errors).map(StubOutcome.throwing))
        return self
    }

    /// Appends results to return or throw, in order.
    @discardableResult public func thenResolve(
        _ result: Result<Output, Failure>, _ results: Result<Output, Failure>...
    ) -> Self {
        registration.append(([result] + results).map(StubOutcome.init(result:)))
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }

    /// Appends suspended calls, resumed through the returned sequence's `control`.
    @discardableResult public func thenSuspend(
        cancellation: PendingCancellationPolicy<Failure> = .ignore
    ) -> _MocksmithThrowingPendingSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        let pending = PendingCall<Arguments, Output, Failure>(member: member)
        registration.append([.suspending(on: pending, cancellation: cancellation)])
        return .init(pending: pending, registration: registration, answer: answerOutcome, member: member)
    }
}

/// A sequence handle that forwards control operations to its pending call.
public struct _MocksmithThrowingPendingSequence<Arguments, Ephemeral, Output, Failure: Error, Answer>: Sendable {
    private let pending: PendingCall<Arguments, Output, Failure>
    private let registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    // Sound: the answer mapping is a stateless generated conversion and shares no state across tasks.
    private nonisolated(unsafe) let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    private let member: String

    /// Used by generated mocks.
    public init(
        pending: PendingCall<Arguments, Output, Failure>,
        registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>,
        member: String
    ) {
        self.pending = pending
        self.registration = registration
        answerOutcome = answer
        self.member = member
    }

    /// The type-safe controller for invocations suspended by this sequence.
    public var control: PendingCall<Arguments, Output, Failure> {
        pending
    }

    /// Appends values to return, in order.
    @discardableResult public func thenReturn(_ value: Output, _ values: Output...) -> Self {
        registration.append(([value] + values).map(StubOutcome.returning))
        return self
    }

    /// Appends a successful outcome.
    @discardableResult public func thenSucceed() -> Self where Output == Void {
        registration.append([.returning(())])
        return self
    }

    /// Appends errors to throw, in order.
    @discardableResult public func thenThrow(_ error: Failure, _ errors: Failure...) -> Self {
        registration.append(([error] + errors).map(StubOutcome.throwing))
        return self
    }

    /// Appends results to return or throw, in order.
    @discardableResult public func thenResolve(
        _ result: Result<Output, Failure>, _ results: Result<Output, Failure>...
    ) -> Self {
        registration.append(([result] + results).map(StubOutcome.init(result:)))
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }

    /// Appends suspended calls, resumed through the returned sequence's `control`.
    @discardableResult public func thenSuspend(
        cancellation: PendingCancellationPolicy<Failure> = .ignore
    ) -> _MocksmithThrowingPendingSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        let pending = PendingCall<Arguments, Output, Failure>(member: member)
        registration.append([.suspending(on: pending, cancellation: cancellation)])
        return .init(pending: pending, registration: registration, answer: answerOutcome, member: member)
    }
}

/// Stubs a synchronous requirement that returns a value and doesn't throw, or a `rethrows` one.
public struct _MocksmithReturnStub<Arguments, Ephemeral, Output, Answer> {
    private let apply: ([StubOutcome<Arguments, Ephemeral, Output>])
        -> _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>

    /// Used by generated mocks.
    public init(
        apply: @escaping ([StubOutcome<Arguments, Ephemeral, Output>])
            -> _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.apply = apply
        answerOutcome = answer
    }

    /// Returns the values in order. The last outcome of the sequence repeats.
    @discardableResult public func willReturn(
        _ value: Output, _ values: Output...
    ) -> _MocksmithReturnSequence<Arguments, Ephemeral, Output, Answer> {
        .init(registration: apply(([value] + values).map(StubOutcome.returning)), answer: answerOutcome)
    }

    /// Computes the outcome of each call from its arguments.
    @discardableResult public func willAnswer(_ answer: Answer) -> _MocksmithReturnSequence<Arguments, Ephemeral, Output, Answer> {
        .init(registration: apply([answerOutcome(answer)]), answer: answerOutcome)
    }

}

/// Appends outcomes to a ``_MocksmithReturnStub``.
public struct _MocksmithReturnSequence<Arguments, Ephemeral, Output, Answer> {
    private let registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>

    /// Used by generated mocks.
    public init(
        registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.registration = registration
        answerOutcome = answer
    }

    /// Appends values to return, in order.
    @discardableResult public func thenReturn(_ value: Output, _ values: Output...) -> Self {
        registration.append(([value] + values).map(StubOutcome.returning))
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }

}

/// Stubs a synchronous throwing requirement that returns a value.
public struct _MocksmithThrowingReturnStub<
    Arguments,
    Ephemeral,
    Output,
    Failure: Error,
    Answer
> {
    private let apply: ([StubOutcome<Arguments, Ephemeral, Output>])
        -> _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>

    /// Used by generated mocks.
    public init(
        apply: @escaping ([StubOutcome<Arguments, Ephemeral, Output>])
            -> _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.apply = apply
        answerOutcome = answer
    }

    /// Returns the values in order. The last outcome of the sequence repeats.
    @discardableResult public func willReturn(
        _ value: Output, _ values: Output...
    ) -> _MocksmithThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        .init(registration: apply(([value] + values).map(StubOutcome.returning)), answer: answerOutcome)
    }

    /// Throws the errors in order. The last outcome of the sequence repeats.
    @discardableResult public func willThrow(
        _ error: Failure, _ errors: Failure...
    ) -> _MocksmithThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        .init(registration: apply(([error] + errors).map(StubOutcome.throwing)), answer: answerOutcome)
    }

    /// Returns or throws each result in order. The last outcome of the sequence repeats.
    @discardableResult public func willResolve(
        _ result: Result<Output, Failure>, _ results: Result<Output, Failure>...
    ) -> _MocksmithThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        .init(registration: apply(([result] + results).map(StubOutcome.init(result:))), answer: answerOutcome)
    }

    /// Computes the outcome of each call from its arguments.
    @discardableResult public func willAnswer(
        _ answer: Answer
    ) -> _MocksmithThrowingReturnSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        .init(registration: apply([answerOutcome(answer)]), answer: answerOutcome)
    }

}

/// Appends outcomes to a ``_MocksmithThrowingReturnStub``.
public struct _MocksmithThrowingReturnSequence<
    Arguments,
    Ephemeral,
    Output,
    Failure: Error,
    Answer
> {
    private let registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Output>

    /// Used by generated mocks.
    public init(
        registration: _MocksmithStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.registration = registration
        answerOutcome = answer
    }

    /// Appends values to return, in order.
    @discardableResult public func thenReturn(_ value: Output, _ values: Output...) -> Self {
        registration.append(([value] + values).map(StubOutcome.returning))
        return self
    }

    /// Appends errors to throw, in order.
    @discardableResult public func thenThrow(_ error: Failure, _ errors: Failure...) -> Self {
        registration.append(([error] + errors).map(StubOutcome.throwing))
        return self
    }

    /// Appends results to return or throw, in order.
    @discardableResult public func thenResolve(
        _ result: Result<Output, Failure>, _ results: Result<Output, Failure>...
    ) -> Self {
        registration.append(([result] + results).map(StubOutcome.init(result:)))
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }

}

/// Stubs a noncopyable-channel requirement that returns a value and doesn't throw.
public struct _MocksmithProduceStub<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Output: ~Copyable,
    Answer
> {
    private let apply: ([TransientStubOutcome<Arguments, Ephemeral, Output>])
        -> _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Output>

    /// Used by generated mocks.
    public init(
        apply: @escaping ([TransientStubOutcome<Arguments, Ephemeral, Output>])
            -> _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.apply = apply
        answerOutcome = answer
    }

    /// Calls the producers in order for new results. The last outcome of the sequence repeats.
    @discardableResult public func willProduce(
        _ producer: @escaping () -> Output, _ producers: (() -> Output)...
    ) -> _MocksmithProduceSequence<Arguments, Ephemeral, Output, Answer> {
        .init(registration: apply(([producer] + producers).map(TransientStubOutcome.producing)), answer: answerOutcome)
    }

    /// Computes the outcome of each call from its arguments.
    @discardableResult public func willAnswer(_ answer: Answer) -> _MocksmithProduceSequence<Arguments, Ephemeral, Output, Answer> {
        .init(registration: apply([answerOutcome(answer)]), answer: answerOutcome)
    }
}

/// Appends outcomes to a ``_MocksmithProduceStub``.
public struct _MocksmithProduceSequence<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Output: ~Copyable,
    Answer
> {
    private let registration: _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Output>

    /// Used by generated mocks.
    public init(
        registration: _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.registration = registration
        answerOutcome = answer
    }

    /// Appends producers to call, in order.
    @discardableResult public func thenProduce(_ producer: @escaping () -> Output, _ producers: (() -> Output)...) -> Self {
        registration.append(([producer] + producers).map(TransientStubOutcome.producing))
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }
}

/// Stubs a throwing noncopyable-channel requirement that returns a value.
public struct _MocksmithThrowingProduceStub<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Output: ~Copyable,
    Failure: Error,
    Answer
> {
    private let apply: ([TransientStubOutcome<Arguments, Ephemeral, Output>])
        -> _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Output>

    /// Used by generated mocks.
    public init(
        apply: @escaping ([TransientStubOutcome<Arguments, Ephemeral, Output>])
            -> _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.apply = apply
        answerOutcome = answer
    }

    /// Calls the producers in order for new results. The last outcome of the sequence repeats.
    @discardableResult public func willProduce(
        _ producer: @escaping () -> Output, _ producers: (() -> Output)...
    ) -> _MocksmithThrowingProduceSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        .init(registration: apply(([producer] + producers).map(TransientStubOutcome.producing)), answer: answerOutcome)
    }

    /// Throws the errors in order. The last outcome of the sequence repeats.
    @discardableResult public func willThrow(
        _ error: Failure, _ errors: Failure...
    ) -> _MocksmithThrowingProduceSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        .init(registration: apply(([error] + errors).map(TransientStubOutcome.throwing)), answer: answerOutcome)
    }

    /// Computes the outcome of each call from its arguments.
    @discardableResult public func willAnswer(
        _ answer: Answer
    ) -> _MocksmithThrowingProduceSequence<Arguments, Ephemeral, Output, Failure, Answer> {
        .init(registration: apply([answerOutcome(answer)]), answer: answerOutcome)
    }
}

/// Appends outcomes to a ``_MocksmithThrowingProduceStub``.
public struct _MocksmithThrowingProduceSequence<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Output: ~Copyable,
    Failure: Error,
    Answer
> {
    private let registration: _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output>
    private let answerOutcome: (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Output>

    /// Used by generated mocks.
    public init(
        registration: _MocksmithTransientStubRegistration<Arguments, Ephemeral, Output>,
        answer: @escaping (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Output>
    ) {
        self.registration = registration
        answerOutcome = answer
    }

    /// Appends producers to call, in order.
    @discardableResult public func thenProduce(_ producer: @escaping () -> Output, _ producers: (() -> Output)...) -> Self {
        registration.append(([producer] + producers).map(TransientStubOutcome.producing))
        return self
    }

    /// Appends errors to throw, in order.
    @discardableResult public func thenThrow(_ error: Failure, _ errors: Failure...) -> Self {
        registration.append(([error] + errors).map(TransientStubOutcome.throwing))
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }
}

/// Stubs a synchronous throwing `Void` requirement.
public struct _MocksmithThrowingVoidStub<
    Arguments,
    Ephemeral,
    Failure: Error,
    Answer
> {
    private let apply: ([StubOutcome<Arguments, Ephemeral, Void>])
        -> _MocksmithStubRegistration<Arguments, Ephemeral, Void>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Void>

    /// Used by generated mocks.
    public init(
        apply: @escaping ([StubOutcome<Arguments, Ephemeral, Void>])
            -> _MocksmithStubRegistration<Arguments, Ephemeral, Void>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Void>
    ) {
        self.apply = apply
        answerOutcome = answer
    }

    /// Lets the call succeed.
    @discardableResult public func willSucceed() -> _MocksmithThrowingVoidSequence<Arguments, Ephemeral, Failure, Answer> {
        .init(registration: apply([.returning(())]), answer: answerOutcome)
    }

    /// Throws the errors in order. The last outcome of the sequence repeats.
    @discardableResult public func willThrow(
        _ error: Failure, _ errors: Failure...
    ) -> _MocksmithThrowingVoidSequence<Arguments, Ephemeral, Failure, Answer> {
        .init(registration: apply(([error] + errors).map(StubOutcome.throwing)), answer: answerOutcome)
    }

    /// Returns or throws each result in order. The last outcome of the sequence repeats.
    @discardableResult public func willResolve(
        _ result: Result<Void, Failure>, _ results: Result<Void, Failure>...
    ) -> _MocksmithThrowingVoidSequence<Arguments, Ephemeral, Failure, Answer> {
        .init(registration: apply(([result] + results).map(StubOutcome.init(result:))), answer: answerOutcome)
    }

    /// Computes the outcome of each call from its arguments.
    @discardableResult public func willAnswer(
        _ answer: Answer
    ) -> _MocksmithThrowingVoidSequence<Arguments, Ephemeral, Failure, Answer> {
        .init(registration: apply([answerOutcome(answer)]), answer: answerOutcome)
    }
}

/// Appends outcomes to a ``_MocksmithThrowingVoidStub``.
public struct _MocksmithThrowingVoidSequence<
    Arguments,
    Ephemeral,
    Failure: Error,
    Answer
> {
    private let registration: _MocksmithStubRegistration<Arguments, Ephemeral, Void>
    private let answerOutcome: (Answer) -> StubOutcome<Arguments, Ephemeral, Void>

    /// Used by generated mocks.
    public init(
        registration: _MocksmithStubRegistration<Arguments, Ephemeral, Void>,
        answer: @escaping (Answer) -> StubOutcome<Arguments, Ephemeral, Void>
    ) {
        self.registration = registration
        answerOutcome = answer
    }

    /// Appends a successful outcome.
    @discardableResult public func thenSucceed() -> Self {
        registration.append([.returning(())])
        return self
    }

    /// Appends errors to throw, in order.
    @discardableResult public func thenThrow(_ error: Failure, _ errors: Failure...) -> Self {
        registration.append(([error] + errors).map(StubOutcome.throwing))
        return self
    }

    /// Appends results to return or throw, in order.
    @discardableResult public func thenResolve(
        _ result: Result<Void, Failure>, _ results: Result<Void, Failure>...
    ) -> Self {
        registration.append(([result] + results).map(StubOutcome.init(result:)))
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }
}

/// Stubs a throwing `Void` requirement on the noncopyable channel.
public struct _MocksmithThrowingProduceVoidStub<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Failure: Error,
    Answer
> {
    private let apply: ([TransientStubOutcome<Arguments, Ephemeral, Void>])
        -> _MocksmithTransientStubRegistration<Arguments, Ephemeral, Void>
    private let answerOutcome: (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Void>

    /// Used by generated mocks.
    public init(
        apply: @escaping ([TransientStubOutcome<Arguments, Ephemeral, Void>])
            -> _MocksmithTransientStubRegistration<Arguments, Ephemeral, Void>,
        answer: @escaping (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Void>
    ) {
        self.apply = apply
        answerOutcome = answer
    }

    /// Lets the call succeed.
    @discardableResult public func willSucceed() -> _MocksmithThrowingProduceVoidSequence<Arguments, Ephemeral, Failure, Answer> {
        .init(registration: apply([.producing { () }]), answer: answerOutcome)
    }

    /// Throws the errors in order. The last outcome of the sequence repeats.
    @discardableResult public func willThrow(
        _ error: Failure, _ errors: Failure...
    ) -> _MocksmithThrowingProduceVoidSequence<Arguments, Ephemeral, Failure, Answer> {
        .init(registration: apply(([error] + errors).map(TransientStubOutcome.throwing)), answer: answerOutcome)
    }

    /// Computes the outcome of each call from its arguments.
    @discardableResult public func willAnswer(
        _ answer: Answer
    ) -> _MocksmithThrowingProduceVoidSequence<Arguments, Ephemeral, Failure, Answer> {
        .init(registration: apply([answerOutcome(answer)]), answer: answerOutcome)
    }
}

/// Appends outcomes to a ``_MocksmithThrowingProduceVoidStub``.
public struct _MocksmithThrowingProduceVoidSequence<
    Arguments: ~Copyable,
    Ephemeral: ~Copyable,
    Failure: Error,
    Answer
> {
    private let registration: _MocksmithTransientStubRegistration<Arguments, Ephemeral, Void>
    private let answerOutcome: (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Void>

    /// Used by generated mocks.
    public init(
        registration: _MocksmithTransientStubRegistration<Arguments, Ephemeral, Void>,
        answer: @escaping (Answer) -> TransientStubOutcome<Arguments, Ephemeral, Void>
    ) {
        self.registration = registration
        answerOutcome = answer
    }

    /// Appends a successful outcome.
    @discardableResult public func thenSucceed() -> Self {
        registration.append([.producing { () }])
        return self
    }

    /// Appends errors to throw, in order.
    @discardableResult public func thenThrow(_ error: Failure, _ errors: Failure...) -> Self {
        registration.append(([error] + errors).map(TransientStubOutcome.throwing))
        return self
    }

    /// Appends an outcome computed from the call's arguments.
    @discardableResult public func thenAnswer(_ answer: Answer) -> Self {
        registration.append([answerOutcome(answer)])
        return self
    }
}
