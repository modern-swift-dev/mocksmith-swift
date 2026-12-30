import ExternalChildProtocols
import Mocksmith
import MocksmithTesting
import Testing

// This target sets `.defaultIsolation(MainActor.self)`, so every declaration here checks that a
// generated mock compiles without inheriting an isolation its factories cannot use.

struct IsolatedToken: ~Copyable { let raw: Int }

@Mockable protocol EmptyService {}
@Mockable(.macro) protocol MacroEmptyService {}

@Mockable protocol OrdinaryService {
    init(seed: Int)
    var count: Int { get set }
    func load(_ id: Int) async throws -> String
    func value(_ input: Int) -> Int
    subscript(_ key: String) -> Int { get set }
}

@Mockable(.macro) protocol MacroOrdinaryService {
    init(seed: Int)
    var count: Int { get set }
    func load(_ id: Int) async throws -> String
    func value(_ input: Int) -> Int
    subscript(_ key: String) -> Int { get set }
}

@Mockable nonisolated protocol NonisolatedService {
    func value(_ input: Int) -> Int
}

@Mockable(.macro) nonisolated protocol MacroNonisolatedService {
    func value(_ input: Int) -> Int
}

@Mockable @MainActor protocol MainActorService {
    func value(_ input: Int) -> Int
}

@Mockable(.macro) @MainActor protocol MacroMainActorService {
    func value(_ input: Int) -> Int
}

@Mockable protocol ActorService: Actor {
    func value(_ input: Int) -> Int
}

@Mockable(.macro) protocol MacroActorService: Actor {
    func value(_ input: Int) -> Int
}

@Mockable protocol StaticService {
    static func make(_ input: Int) -> String
    static var shared: Int { get set }
}

@Mockable(.macro) protocol MacroStaticService {
    static func make(_ input: Int) -> String
    static var shared: Int { get set }
}

@Mockable protocol AssociatedService {
    associatedtype Item
    func echo(_ item: Item) -> Item
}

@Mockable(.macro) protocol MacroAssociatedService {
    associatedtype Item
    func echo(_ item: Item) -> Item
}

@Mockable protocol NoncopyableService: ~Copyable {
    @MockNoncopyable func store(_ token: consuming IsolatedToken, at index: Int) -> Int
    @MockNoncopyable subscript(_ index: Int) -> IsolatedToken { get set }
}

@Mockable(.macro) protocol MacroNoncopyableService: ~Copyable {
    @MockNoncopyable func store(_ token: consuming IsolatedToken, at index: Int) -> Int
    @MockNoncopyable subscript(_ index: Int) -> IsolatedToken { get set }
}

protocol LocalParent {
    func inherited() -> Int
}

@Mockable protocol LocalChild: LocalParent {
    func own() -> Int
}

nonisolated protocol NonisolatedParent {
    func inherited() -> Int
}

@Mockable protocol NonisolatedChild: NonisolatedParent {
    func own() -> Int
}

/// The parent's module does not set a default isolation.
@Mockable protocol ExternalChild: ExternalNamedProtocol {
    func own() -> Int
}

struct DefaultIsolationTests {
    @Test func `mocks empty protocols`() {
        VerifyNoMoreInteractions(EmptyServiceMock())
        VerifyNoMoreInteractions(MacroEmptyServiceMock())
    }

    @Test func `mocks ordinary protocols`() async throws {
        let mock = OrdinaryServiceMock(seed: 1)
        Given(mock).load(.value(2)).willReturn("two")
        Given(mock).value(.any).willAnswer { $0 + 1 }
        Given(mock).subscriptGet(.any).willReturn(3)
        let count = MockState(mock).count(initial: 4)
        mock.count = 5
        #expect(try await mock.load(2) == "two")
        #expect(mock.value(1) == 2)
        #expect(mock["key"] == 3)
        #expect(count.value == 5)
        Verify(mock, 1).initializer(seed: .value(1))
        #expect(Calls(mock).value(.any).arguments == [1])
        VerifyInOrder { order in
            order.expect(mock).value(.value(1))
            order.expect(mock).subscriptGet(.value("key"))
        }

        let macro = MacroOrdinaryServiceMock(seed: 1)
        Given(macro).value(.any).willReturn(6)
        #expect(macro.value(1) == 6)
        Verify(macro, 1).value(.value(1))
    }

    @Test nonisolated func `mocks nonisolated protocols outside the main actor`() {
        let mock = NonisolatedServiceMock()
        Given(mock).value(.any).willReturn(1)
        let service: any NonisolatedService = mock
        #expect(service.value(2) == 1)
        Verify(mock, 1).value(.value(2))

        let macro = MacroNonisolatedServiceMock()
        Given(macro).value(.any).willReturn(1)
        let macroService: any MacroNonisolatedService = macro
        #expect(macroService.value(2) == 1)
        Verify(macro, 1).value(.value(2))
    }

    @Test func `mocks main actor protocols`() {
        let mock = MainActorServiceMock()
        Perform(mock).value(.any) { _ in }
        Given(mock).value(.any).willReturn(1)
        #expect(mock.value(2) == 1)
        Verify(mock, 1).value(.value(2))

        let macro = MacroMainActorServiceMock()
        Given(macro).value(.any).willReturn(1)
        #expect(macro.value(2) == 1)
    }

    @Test func `mocks actor protocols`() async {
        let mock = ActorServiceMock()
        Given(mock).value(.any).willReturn(1)
        #expect(await mock.value(2) == 1)
        Verify(mock, 1).value(.value(2))

        let macro = MacroActorServiceMock()
        Given(macro).value(.any).willReturn(1)
        #expect(await macro.value(2) == 1)
    }

    @Test(.isolatedStaticMocks) func `mocks static requirements`() {
        Given(StaticServiceMock.self).make(.value(1)).willReturn("one")
        let shared = MockState(StaticServiceMock.self).shared(initial: 2)
        #expect(StaticServiceMock.make(1) == "one")
        StaticServiceMock.shared = 3
        #expect(shared.value == 3)
        Verify(StaticServiceMock.self, 1).make(.value(1))

        Given(MacroStaticServiceMock.self).make(.any).willReturn("one")
        #expect(MacroStaticServiceMock.make(1) == "one")
    }

    @Test func `mocks associated types`() {
        let mock = AssociatedServiceMock<Int>()
        Given(mock).echo(.any).willAnswer { $0 }
        #expect(mock.echo(1) == 1)

        let macro = MacroAssociatedServiceMock<Int>()
        Given(macro).echo(.any).willAnswer { $0 }
        #expect(macro.echo(1) == 1)
    }

    @Test func `mocks noncopyable requirements with several arguments`() {
        let mock = NoncopyableServiceMock()
        Given(mock).store(.matching { $0.raw == 7 }, at: .value(1)).willProduce { 2 }
        Given(mock).subscriptSet(.any, value: .any)
        #expect(mock.store(IsolatedToken(raw: 7), at: 1) == 2)
        mock[0] = IsolatedToken(raw: 1)
        Verify(mock, 1).store(at: ())
        Verify(mock, 1).subscriptSet()

        let macro = MacroNoncopyableServiceMock()
        Given(macro).store(.any, at: .any).willProduce { 2 }
        #expect(macro.store(IsolatedToken(raw: 7), at: 1) == 2)
    }

    @Test func `mocks inherited requirements`() {
        let local = LocalChildMock()
        Given(local).inherited().willReturn(1)
        Given(local).own().willReturn(2)
        #expect(local.inherited() + local.own() == 3)

        let nonisolated = NonisolatedChildMock()
        Given(nonisolated).inherited().willReturn(1)
        Given(nonisolated).own().willReturn(2)
        #expect(nonisolated.inherited() + nonisolated.own() == 3)

        let external = ExternalChildMock()
        Given(external).name().willReturn("name")
        Given(external).own().willReturn(1)
        let parent: any ExternalNamedProtocol = external
        #expect(parent.name() == "name")
        #expect(external.own() == 1)
    }
}
