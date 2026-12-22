import Foundation

/// Defines instance-level mock configuration, verification, and reset operations.
public protocol Mock: AnyObject {
    /// The selectors that register stubbed outcomes.
    associatedtype Given
    /// The selectors that check recorded calls.
    associatedtype Verify
    /// The selectors that register actions to run on matching calls.
    associatedtype Perform
    /// Returns the stubbing selectors. Tests normally write `Given(mock)`.
    func given() -> Given
    /// Returns the action selectors. Tests normally write `Perform(mock)`.
    func perform() -> Perform
    /// Returns verification selectors. Calling a selector immediately checks the number of matching
    /// calls against `count`.
    ///
    /// - Parameters:
    ///   - count: How many matching calls are required.
    ///   - report: Receives the result of each check, whether it succeeded or failed.
    func verification(
        count: Count,
        report: @escaping (VerificationResult) -> Void
    ) -> Verify
    /// Clears the state selected by `scopes` for every member of this mock. Calling it with no scopes
    /// clears nothing; the `resetMock(_:scopes:)` function defaults to all of them.
    func resetMock(_ scopes: MockScope...)
}

public protocol _MocksmithExhaustiveMock: Mock {
    var _mocksmithUnverifiedInvocations: [_MocksmithInvocation] { get }
}

/// Opt-in support for generated typed call-history selectors.
public protocol _MocksmithCallInspectable: Mock {
    associatedtype Calls
    func _mocksmithCalls() -> Calls
}

/// Opt-in support for generated property-state selectors.
public protocol _MocksmithStateControllable: Mock {
    associatedtype MockState
    func _mocksmithState() -> MockState
}
