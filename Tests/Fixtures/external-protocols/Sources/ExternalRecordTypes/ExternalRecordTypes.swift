public struct ExternalRecord: Sendable {
    public let id: Int
}

/// Shares its name with a type of ExternalPayloadTypes.
public struct ExternalPayload: Sendable {}

public func makeExternalRecord(id: Int) -> ExternalRecord {
    ExternalRecord(id: id)
}
