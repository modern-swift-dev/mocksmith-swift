import Foundation

/// Errors thrown by mock runtime operations.
public enum MockError: Error, Equatable, Sendable {
    /// No stub matched a call. The associated value names the member, such as `fetch(id:)`.
    ///
    /// Requirements declared `throws` without an error type throw this. Other unstubbed requirements stop
    /// the process, unless a ``MockDefaultPolicy`` supplies a result.
    case unstubbed(String)
}
