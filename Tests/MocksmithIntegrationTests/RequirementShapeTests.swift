import Mocksmith
import MocksmithTesting
import Testing

@Mockable protocol ParenthesizedOpaqueService {
    init(_ seed: some Hashable)
    func store(_ value: some Hashable) -> Int
    subscript(_ key: some Hashable) -> Int { get }
}

@Mockable protocol PackInitializerService {
    init<each Value>(_ values: repeat each Value)
}

@Mockable protocol TuplePackInitializerService {
    init<each Value>(_ values: (repeat each Value))
}

/// These share their names with the mock's own entry points.
@Mockable protocol EntryPointNameService {
    func given()
    func perform()
    var verification: Int { get }
}

struct RequirementShapeTests {
    @Test func `parenthesized opaque parameters are ordinary generic parameters`() {
        let mock = ParenthesizedOpaqueServiceMock(1)
        Given(mock).store(Parameter<String>.value("a")).willReturn(2)
        Given(mock).subscriptGet(Parameter<Int>.any).willReturn(3)
        #expect(mock.store("a") == 2)
        #expect(mock[4] == 3)
        Verify(mock, 1).initializer(Parameter<Int>.value(1))
        Verify(mock, 1).store(Parameter<String>.value("a"))
        Verify(mock, 1).subscriptGet(Parameter<Int>.value(4))
    }

    @Test func `initializers record a pack or a tuple of one`() {
        let pack = PackInitializerServiceMock(1, "a")
        Verify(pack, 1).initializer(Parameter<Int>.value(1), Parameter<String>.value("a"))

        let tuple = TuplePackInitializerServiceMock((1, "a"))
        Verify(tuple, 1).initializer(Parameter<(Int, String)>.matching { $0 == (1, "a") })
    }

    @Test func `methods named like mock entry points work through the protocol`() {
        let mock = EntryPointNameServiceMock()
        Given(mock).given()
        Given(mock).perform()
        Given(mock).verification.willReturn(1)
        let service: any EntryPointNameService = mock
        service.given()
        service.perform()
        #expect(service.verification == 1)
        Verify(mock, 1).given()
        Verify(mock, 1).perform()
    }
}
