import Foundation

/// Defines type-level mock configuration, verification, and reset operations.
public protocol StaticMock {
    /// The selectors that register stubbed outcomes for static members.
    associatedtype StaticGiven
    /// The selectors that check recorded static calls.
    associatedtype StaticVerify
    /// The selectors that register actions to run on matching static calls.
    associatedtype StaticPerform
    /// Returns the static stubbing selectors. Tests normally write `Given(MyMock.self)`.
    static func given() -> StaticGiven
    /// Returns the static action selectors. Tests normally write `Perform(MyMock.self)`.
    static func perform() -> StaticPerform
    /// Returns verification selectors for static members. Calling a selector immediately checks the
    /// number of matching calls against `count`.
    ///
    /// - Parameters:
    ///   - count: How many matching calls are required.
    ///   - report: Receives the result of each check, whether it succeeded or failed.
    static func verification(
        count: Count,
        report: @escaping (VerificationResult) -> Void
    ) -> StaticVerify
    /// Clears the state selected by `scopes` for every static member of this mock type. Calling it with
    /// no scopes clears nothing; the `resetMock(_:scopes:)` function defaults to all of them.
    static func resetMock(_ scopes: MockScope...)
}

public protocol _MocksmithExhaustiveStaticMock: StaticMock {
    static var _mocksmithUnverifiedInvocations: [_MocksmithInvocation] { get }
}

/// Opt-in support for generated typed static call-history selectors.
public protocol _MocksmithStaticCallInspectable: StaticMock {
    associatedtype StaticCalls
    static func _mocksmithStaticCalls() -> StaticCalls
}

/// Opt-in support for generated static property-state selectors.
public protocol _MocksmithStaticStateControllable: StaticMock {
    associatedtype StaticMockState
    static func _mocksmithStaticState() -> StaticMockState
}
