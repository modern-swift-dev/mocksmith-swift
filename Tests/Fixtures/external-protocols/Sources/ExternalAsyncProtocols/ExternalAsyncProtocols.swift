/// Not `Sendable`, so it can't leave the actor of a caller that keeps it.
public final class ExternalDraft {
    public var text: String

    public init(text: String) {
        self.text = text
    }
}

/// This module enables `NonisolatedNonsendingByDefault`, so these run on the caller's actor.
public protocol ExternalAsyncStore {
    var current: ExternalDraft { get async }
    func save(_ draft: ExternalDraft) async throws -> Int
}
