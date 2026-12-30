import Mocksmith
import MocksmithTesting
import Testing

struct MultiArgumentToken: ~Copyable { let raw: Int }

/// Newer than the deployment target, so using it outside an available declaration does not compile.
@available(macOS 99, iOS 99, tvOS 99, watchOS 99, *)
struct FutureOptions {}

@Mockable protocol FutureNoncopyableService {
    @available(macOS 99, iOS 99, tvOS 99, watchOS 99, *)
    @MockNoncopyable func store(_ token: consuming MultiArgumentToken, options: FutureOptions) -> Int
    @available(macOS 99, iOS 99, tvOS 99, watchOS 99, *)
    @MockNoncopyable subscript(_ options: FutureOptions) -> MultiArgumentToken { get set }
}

@available(macOS 15, iOS 18, *)
@Mockable protocol AvailableNoncopyableService {
    @available(macOS 15, iOS 18, *)
    @MockNoncopyable func store(_ token: consuming MultiArgumentToken, at index: Int) -> Int
    @available(macOS 15, iOS 18, *)
    @MockNoncopyable subscript(_ index: Int) -> MultiArgumentToken { get set }
}

struct InoutFailure: Error {}

@Mockable protocol InoutNoncopyableService {
    @MockNoncopyable func swap(_ first: inout MultiArgumentToken, _ second: inout MultiArgumentToken)
    @MockNoncopyable func refresh(_ token: inout MultiArgumentToken, count: inout Int) async throws -> MultiArgumentToken
    @MockNoncopyable func check(_ token: inout MultiArgumentToken, _ index: Int) throws(InoutFailure) -> Int
    @MockNoncopyable func use(_ token: consuming MultiArgumentToken, count: inout Int) -> Int
}

@Mockable protocol OpaqueIndexNoncopyableService {
    @MockNoncopyable subscript(_ index: some Hashable) -> MultiArgumentToken { get }
}

struct NoncopyableMultiArgumentTests {
    @Test func `available members with several arguments compile and work`() {
        let mock = AvailableNoncopyableServiceMock()
        Given(mock).store(.matching { $0.raw == 1 }, at: .value(2)).willProduce { 3 }
        Given(mock).subscriptSet(.value(4), value: .any)
        #expect(mock.store(MultiArgumentToken(raw: 1), at: 2) == 3)
        mock[4] = MultiArgumentToken(raw: 5)
        Verify(mock, 1).store(at: ())
        Verify(mock, 1).subscriptSet()
        VerifyNoMoreInteractions(FutureNoncopyableServiceMock())
    }

    @Test func `inout arguments keep their values beside other arguments`() async throws {
        let mock = InoutNoncopyableServiceMock()
        var first = MultiArgumentToken(raw: 1)
        var second = MultiArgumentToken(raw: 2)
        var seen: [Int] = []
        Perform(mock).swap(.any, .any) { seen = [$0.raw, $1.raw] }
        mock.swap(&first, &second)
        #expect(seen == [1, 2])
        #expect([first.raw, second.raw] == [1, 2])

        var count = 3
        Given(mock).refresh(.any, count: .value(3)).willProduce { MultiArgumentToken(raw: 4) }
        #expect(try await mock.refresh(&first, count: &count).raw == 4)
        #expect([first.raw, count] == [1, 3])

        Given(mock).check(.any, .any).willThrow(InoutFailure())
        #expect(throws: InoutFailure.self) { try mock.check(&second, 0) }
        #expect(second.raw == 2)

        Given(mock).use(.any, count: .any).willProduce { 5 }
        #expect(mock.use(MultiArgumentToken(raw: 6), count: &count) == 5)
        #expect(count == 3)
        Verify(mock, 1).swap()
        Verify(mock, 1).use(count: ())
    }

    @Test func `an opaque index selects its own channel`() {
        let mock = OpaqueIndexNoncopyableServiceMock()
        Given(mock).subscriptGet(Parameter<Int>.value(1)).willProduce { MultiArgumentToken(raw: 2) }
        #expect(mock[1].raw == 2)
        Verify(mock, 1).subscriptGet(_MockOpaque0Type: Int.self)
        Verify(mock, .never).subscriptGet(_MockOpaque0Type: String.self)
    }
}
