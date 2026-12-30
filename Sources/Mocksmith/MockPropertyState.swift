import Synchronization

/// Thread-safe mutable storage installed as the outcome of a mock property getter.
///
/// Sendable under the mock contract: mocks are test doubles, so user-supplied values, matchers, actions,
/// and answers are assumed safe to use from any thread that calls the mock.
public final class MockPropertyState<Value, Failure: Error>: Sendable {
    private let storedResult: Mutex<Result<Value, Failure>>

    /// Creates a controller whose outcome starts as `result`. Tests normally get one from
    /// `MockState(mock)`, which also connects it to the mock property.
    public init(initial result: Result<Value, Failure>) {
        // Nothing else can reach the new mutex yet; the value is shared across threads by design, as before.
        nonisolated(unsafe) let result = result
        storedResult = Mutex(result)
    }

    /// The outcome returned by the controlled property getter.
    public var result: Result<Value, Failure> {
        get { storedResult.withLock { $0 } }
        set {
            // Only the mutex touches the stored result; the value reaches the reading thread by design, as before.
            nonisolated(unsafe) let newValue = newValue
            let sent: () -> sending Result<Value, Failure> = { newValue }
            let retired = storedResult.withLock { state in
                let retired = state
                state = sent()
                return retired
            }
            withExtendedLifetime(retired) {}
        }
    }

    /// Makes later reads of the property return `value`.
    public func succeed(with value: Value) {
        result = .success(value)
    }

    /// Makes later reads of the property throw `failure`.
    public func fail(with failure: Failure) {
        result = .failure(failure)
    }

    /// Resolves the current outcome using the property's declared failure type.
    public func get() throws(Failure) -> Value {
        try result.get()
    }
}

public extension MockPropertyState where Failure == Never {
    /// Creates a controller whose outcome starts as the value `value`.
    convenience init(initial value: Value) {
        self.init(initial: .success(value))
    }

    /// The value returned by a controlled nonthrowing property getter.
    var value: Value {
        get { result.get() }
        set { result = .success(newValue) }
    }
}

/// Installs and returns a property's controller when called as `member(initial:)`.
///
/// A parameter declared with a function type is nonescaping, even behind a type alias. Taking the initial
/// value as the generic `Initial` instead lets a closure property's value be stored.
public struct _MocksmithStateInitializer<Initial, State> {
    private let install: (Initial) -> State

    public init(_ install: @escaping (Initial) -> State) {
        self.install = install
    }

    public func callAsFunction(initial: Initial) -> State {
        install(initial)
    }
}
