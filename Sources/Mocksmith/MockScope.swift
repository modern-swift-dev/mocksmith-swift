import Foundation

/// Selects mock state categories cleared by reset operations.
public enum MockScope: Hashable, Sendable {
    /// Recorded calls and their verification marks. A ``PendingCall`` keeps its own record of calls,
    /// which a reset does not clear.
    case invocations
    /// Stubbed outcomes, including those registered with `Given` and the getter stub installed by
    /// `MockState`.
    case stubs
    /// Registered actions, including those added with `Perform` and the one that writes assignments
    /// back to a `MockState` property.
    case actions

    /// Every scope.
    public static let all: Set<MockScope> = [.invocations, .stubs, .actions]
}
