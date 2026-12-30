import Synchronization

/// Captors record only while a successful verification replays its matching invocations, so
/// stub selection, call histories, partial matches, and failed verifications never capture.
enum ArgumentCapture {
    @TaskLocal static var isRecording = false

    /// Runs `replay`, which re-evaluates the matchers of verified invocations, with captors recording.
    static func record(_ replay: () -> Void) {
        $isRecording.withValue(true, operation: replay)
    }

    /// Runs a predicate supplied by the test with captors not recording: a mock it calls may select stubs or
    /// actions, or read a history, whose captors aren't part of the verification being replayed.
    static func pausing(_ predicate: () -> Bool) -> Bool {
        isRecording ? $isRecording.withValue(false, operation: predicate) : predicate()
    }
}

/// Thread-safe collector for argument values matched by a capturing parameter.
public final class ArgumentCaptor<Value>: Sendable {
    private let storage = Mutex<[Value]>([])

    /// Creates an empty captor. Pass it to ``Parameter/capturing(_:)`` to fill it.
    public init() {}
    /// Every captured value, oldest first. Each successful verification that uses the captor appends
    /// its matching arguments, so verifying the same calls twice captures them twice.
    public var values: [Value] {
        storage.withLock { $0 }
    }

    /// The most recently captured value, or `nil` when nothing was captured.
    public var lastValue: Value? {
        storage.withLock { $0.last }
    }

    /// Discards the captured values. Mocks keep their recorded calls and verification state.
    public func reset() {
        let retired = storage.withLock { state in
            let retired = state
            state.removeAll()
            return retired
        }
        withExtendedLifetime(retired) {}
    }

    func append(_ value: Value) {
        // Only the mutex touches the array; the argument itself reaches the test thread by design, as before.
        nonisolated(unsafe) let value = value
        let sent: () -> sending Value = { value }
        storage.withLock { $0.append(sent()) }
    }
}
