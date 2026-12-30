import ExternalRecordTypes

public protocol ExternalRecordHandler {
    func handle(_ record: ExternalRecord) -> [ExternalRecord]
}
