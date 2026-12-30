import ExternalChildProtocols
import ExternalPayloadTypes
import ExternalRecordProtocols
import func ExternalRecordTypes.makeExternalRecord
import Mocksmith
import MocksmithTesting
import Testing

/// Shares its name with the type that `ExternalRecordHandler` uses.
struct ExternalRecord {
    let name: String
}

/// The parent's file also imports a module that declares an `ExternalPayload`.
@Mockable protocol ShadowedTypeChild: ExternalRecordHandler {
    func rename(_ record: ExternalRecord) -> String
    func send(_ payload: ExternalPayload) -> Int
}

@Test private func `inherited types keep the meaning they have in the parent's file`() {
    let mock = ShadowedTypeChildMock()
    Given(mock).handle(.matching { $0.id == 1 }).willReturn([makeExternalRecord(id: 2)])
    Given(mock).rename(.matching { $0.name == "old" }).willReturn("new")
    Given(mock).send(.matching { $0.size == 3 }).willReturn(4)

    let handler: any ExternalRecordHandler = mock
    #expect(handler.handle(makeExternalRecord(id: 1)).map(\.id) == [2])
    #expect(mock.rename(ExternalRecord(name: "old")) == "new")
    #expect(mock.send(ExternalPayload(size: 3)) == 4)
}

/// The parent's file imports Foundation, which declares another `Operation`.
@Mockable protocol ImportedTypeChild: ExternalSchedule {
    func run(_ operation: Operation) -> Operation
}

@Test private func `an import of the parent's file does not make a type ambiguous`() {
    let mock = ImportedTypeChildMock()
    Given(mock).run(.value(Operation(step: 1))).willReturn(Operation(step: 2))
    #expect(mock.run(Operation(step: 1)) == Operation(step: 2))
}

/// Shares its name with the alias in an extension of `ExternalAliasing`.
struct ExternalAlias {}

protocol LocalAliasing {
    func alias(_ value: Int) -> Int
    func local(_ value: ExternalAlias)
}

@Mockable protocol AliasingChild: ExternalAliasing, LocalAliasing {}

@Test private func `an alias in an extension of a parent is the parent's`() {
    let mock = AliasingChildMock()
    Given(mock).alias(.value(1)).willReturn(2)
    Given(mock).local(.any)
    mock.local(ExternalAlias())
    #expect(mock.alias(1) == 2)
}

struct ScopedValue: Equatable {
    let raw: Int
}

protocol ScopedValueProvider {
    associatedtype ScopedValue
    func provide() -> ScopedValue
}

protocol ScopedValueUser {
    func use(_ value: ScopedValue) -> Int
}

@Mockable protocol ScopedValueThenGlobal: ScopedValueProvider, ScopedValueUser {}
@Mockable protocol GlobalThenScopedValue: ScopedValueUser, ScopedValueProvider {}

@Test private func `an associated type does not capture a global type of another parent`() {
    let first = ScopedValueThenGlobalMock<String>()
    Given(first).provide().willReturn("provided")
    Given(first).use(.value(ScopedValue(raw: 1))).willReturn(2)
    #expect(first.provide() == "provided")
    #expect(first.use(ScopedValue(raw: 1)) == 2)

    let second = GlobalThenScopedValueMock<Bool>()
    Given(second).provide().willReturn(true)
    Given(second).use(.any).willReturn(3)
    #expect(second.provide())
    #expect(second.use(ScopedValue(raw: 0)) == 3)
}

struct ScopedAlias: Equatable {
    let raw: Int
}

protocol ScopedAliasParent {
    typealias ScopedAlias = Int
    func aliased() -> ScopedAlias
}

protocol ScopedAliasUser {
    func global() -> ScopedAlias
}

@Mockable protocol ScopedAliasChild: ScopedAliasParent, ScopedAliasUser {}

@Test private func `a type alias of a parent is not confused with a global type`() {
    let mock = ScopedAliasChildMock()
    Given(mock).aliased().willReturn(1)
    Given(mock).global().willReturn(ScopedAlias(raw: 2))
    #expect(mock.aliased() == 1)
    let global: ScopedAlias = mock.global()
    #expect(global.raw == 2)
}
