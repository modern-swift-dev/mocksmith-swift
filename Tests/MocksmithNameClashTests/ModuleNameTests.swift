import ExternalRecordProtocols
import func ExternalRecordTypes.makeExternalRecord
import Mocksmith
import MocksmithTesting
import Testing

/// Shares its name with the type that `ExternalRecordHandler` uses.
struct ExternalRecord: Equatable { var value = 0 }
/// Shares its name with the module of that type.
struct ExternalRecordTypes: Equatable { var value = 0 }

@Mockable protocol ModuleNameChild: ExternalRecordHandler {
    func rename(_ record: ExternalRecord) -> ExternalRecordTypes
}

@Test private func `an inherited type is found beside types named like it and like its module`() {
    let mock = ModuleNameChildMock()
    Given(mock).handle(.matching { $0.id == 1 }).willReturn([makeExternalRecord(id: 2)])
    Given(mock).rename(.value(ExternalRecord(value: 3))).willReturn(ExternalRecordTypes(value: 4))

    let handler: any ExternalRecordHandler = mock
    #expect(handler.handle(makeExternalRecord(id: 1)).map(\.id) == [2])
    #expect(mock.rename(ExternalRecord(value: 3)) == ExternalRecordTypes(value: 4))
}
