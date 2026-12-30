import ExternalRecordTypes

public protocol ExternalRecordHandler {
    func handle(_ record: ExternalRecord) -> [ExternalRecord]
}

/// Uses an alias that only its extension declares.
public protocol ExternalAliasing {
    func alias(_ value: ExternalAlias) -> ExternalAlias
}

public extension ExternalAliasing {
    typealias ExternalAlias = Int
}
