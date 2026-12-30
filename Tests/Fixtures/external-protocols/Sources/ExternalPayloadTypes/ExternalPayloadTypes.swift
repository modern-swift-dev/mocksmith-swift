public struct ExternalPayload: Sendable {
    public let size: Int

    public init(size: Int) {
        self.size = size
    }
}

/// Shares its name with a type of Foundation.
public struct Operation: Sendable, Equatable {
    public let step: Int

    public init(step: Int) {
        self.step = step
    }
}
