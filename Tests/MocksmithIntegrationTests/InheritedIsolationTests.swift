import Mocksmith
import MocksmithTesting
import Testing

protocol NonisolatedLoader {
    init(seed: Int)
    static func shared() -> Int
    static var limit: Int { get }
    var state: Int { get set }
    subscript(_ key: String) -> Int { get set }
    func load() -> Int
    func refresh(_ id: Int) async throws -> Int
    @discardableResult func reload() -> Bool
}

@MainActor private func requireMainActor() -> Int {
    7
}

/// Uses the requirements from code that has no isolation.
private func exercise<Loader: NonisolatedLoader>(_ loader: Loader) async throws -> [Int] {
    var loader = loader
    loader.state = 5
    loader["key"] = 6
    loader.reload()
    return try await [loader.load(), loader.refresh(3), loader.state, loader["key"], Loader.shared(), Loader.limit]
}

private func stub(_ mock: some Mock & NonisolatedLoader, _ configure: () -> Void) async throws -> [Int] {
    configure()
    return try await exercise(mock)
}

// MARK: - Isolation declared on the child

@Mockable @MainActor protocol MainActorViewModel: NonisolatedLoader {
    func show() -> Int
    func load() -> Int
}

@Test(.isolatedStaticMocks) private func `main actor child inherits nonisolated requirements`() async throws {
    let mock = MainActorViewModelMock(seed: 1)
    let values = try await stub(mock) {
        Given(mock).load().willReturn(1)
        Given(mock).refresh(.value(3)).willReturn(2)
        Given(mock).state.willReturn(3)
        Given(mock).state(set: .any)
        Given(mock).subscriptGet(.value("key")).willReturn(4)
        Given(mock).subscriptSet(.any, value: .any)
        Given(mock).reload().willReturn(true)
        Given(MainActorViewModelMock.self).shared().willReturn(5)
        Given(MainActorViewModelMock.self).limit.willReturn(6)
    }

    #expect(values == [1, 2, 3, 4, 5, 6])
    Verify(mock, 1).initializer(seed: .value(1))
    Verify(mock, 1).state(set: .value(5))
    Verify(mock, 1).subscriptSet(.value("key"), value: .value(6))
}

// MARK: - Isolation inherited from another parent

@MainActor protocol MainActorScreen {
    func show(_ present: @MainActor () -> Int) -> Int
}

protocol MainActorScreenChild: MainActorScreen {
    func close() -> Int
}

@Mockable protocol LoaderThenScreen: NonisolatedLoader, MainActorScreenChild {
    func own() -> Int
}

@Mockable protocol ScreenThenLoader: MainActorScreenChild, NonisolatedLoader {}

/// Compiles only while these witnesses can call isolated code synchronously.
@MainActor private func useIsolatedRequirements(_ mock: LoaderThenScreenMock) -> [Int] {
    Perform(mock).show { present in _ = MainActor.assumeIsolated { present() } }
    return [mock.show(requireMainActor), mock.close(), mock.own()]
}

@Test private func `isolation from another parent keeps each parent's isolation`() async {
    let mock = LoaderThenScreenMock(seed: 1)
    Given(mock).load().willReturn(1)
    Given(mock).show().willReturn(2)
    Given(mock).close().willReturn(3)
    Given(mock).own().willReturn(4)
    let loader: any NonisolatedLoader = mock

    #expect(loader.load() == 1)
    #expect(await useIsolatedRequirements(mock) == [2, 3, 4])

    let reversed = ScreenThenLoaderMock(seed: 2)
    Given(reversed).load().willReturn(5)
    #expect(reversed.load() == 5)
}

// MARK: - Other isolation domains

@globalActor actor PersistenceStore {
    static let shared = PersistenceStore()
}

@Mockable @PersistenceStore protocol CustomActorChild: NonisolatedLoader {
    func persist() -> Int
}

@PersistenceStore private func persist(_ mock: CustomActorChildMock) -> Int {
    mock.persist()
}

@Test private func `custom global actor child inherits nonisolated requirements`() async {
    let mock = CustomActorChildMock(seed: 1)
    Given(mock).load().willReturn(1)
    Given(mock).persist().willReturn(2)

    #expect(mock.load() == 1)
    #expect(await persist(mock) == 2)
}

protocol NonisolatedNamed {
    var name: String { get }
    func describe() -> String
}

@Mockable protocol ActorChild: Actor, NonisolatedNamed {
    func value() -> Int
}

@Test private func `actor child inherits nonisolated requirements`() async {
    let mock = ActorChildMock()
    Given(mock).name.willReturn("name")
    Given(mock).describe().willReturn("text")
    Given(mock).value().willReturn(1)
    let named: any NonisolatedNamed = mock

    #expect(named.name == "name")
    #expect(named.describe() == "text")
    #expect(await mock.value() == 1)
}

@Mockable nonisolated protocol NonisolatedChild: MainActorScreen {
    func own() -> Int
}

@Test private func `nonisolated child keeps its own requirements nonisolated`() async {
    let mock = await NonisolatedChildMock()
    Given(mock).own().willReturn(1)
    Given(mock).show().willReturn(2)

    #expect(mock.own() == 1)
    #expect(await MainActor.run { mock.show(requireMainActor) } == 2)
}

// MARK: - Isolation declared on single requirements

protocol PartlyIsolated {
    @MainActor func isolated() -> Int
    func restated() -> Int
}

@MainActor protocol RestatedOnMainActor {
    func restated() -> Int
}

@Mockable protocol RestatedChild: PartlyIsolated, RestatedOnMainActor {}

@Test private func `a requirement restated without isolation has a nonisolated witness`() async {
    let mock = await RestatedChildMock()
    Given(mock).isolated().willReturn(1)
    Given(mock).restated().willReturn(2)

    #expect(await mock.isolated() == 1)
    #expect(mock.restated() == 2)
}

protocol IsolatedRequirements {
    @MainActor var count: Int { get }
    @MainActor func refresh() -> Int
}

protocol PlainIsolationRequirements {
    var count: Int { get }
    func refresh() -> Int
}

@Mockable protocol IsolatedThenPlain: IsolatedRequirements, PlainIsolationRequirements {}
@Mockable protocol PlainThenIsolated: PlainIsolationRequirements, IsolatedRequirements {}

@Test private func `a requirement isolated by one parent has a nonisolated witness in any parent order`() {
    let first = IsolatedThenPlainMock()
    Given(first).count.willReturn(1)
    Given(first).refresh().willReturn(2)
    #expect(first.count == 1)
    #expect(first.refresh() == 2)

    let second = PlainThenIsolatedMock()
    Given(second).count.willReturn(3)
    Given(second).refresh().willReturn(4)
    #expect(second.count == 3)
    #expect(second.refresh() == 4)
}
