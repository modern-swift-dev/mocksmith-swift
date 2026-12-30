import Mocksmith
import MocksmithTesting
import Testing

struct ResultOverloadFailure: Error, Equatable {}

struct ResultOverloadToken: ~Copyable { let raw: Int }

// swiftformat:disable opaqueGenericParameters
@Mockable protocol ResultOverloadService {
    func make<T>(_ value: T) -> Int
    func make<Value>(_ value: Value) -> String
    func convert<T: Numeric>(_ value: Int) -> T
    func convert<T: Numeric>(_ value: Int) -> [T]

    subscript(_ index: Int) -> String { get set }
    subscript(_ index: Int) -> Int { get set }
    subscript<Key: Hashable>(key key: Key) -> String { get }
    subscript<Key: Hashable>(key key: Key) -> Int { get }
    @MockNoncopyable subscript(token index: Int) -> ResultOverloadToken { get set }
    subscript(token index: Int) -> Int { get }
}

// swiftformat:enable opaqueGenericParameters

@Mockable protocol GenericResultFailureService {
    func load<T>(_ id: Int) throws -> T
    func loadLater<T>(_ id: Int) async throws -> T
    subscript<T>(_ id: Int) -> T { get throws }
}

struct ResultOverloadTests {
    @Test func `generic methods that differ only in result type take returning`() {
        let mock = ResultOverloadServiceMock()
        var performed: [String] = []
        Given(mock).make(returning: Int.self, .value("a")).willReturn(1)
        Given(mock).make(returning: String.self, .value("a")).willReturn("one")
        Perform(mock).make(returning: String.self, .value("a")) { performed.append($0) }

        let number: Int = mock.make("a")
        let text: String = mock.make("a")
        #expect(number == 1)
        #expect(text == "one")
        #expect(performed == ["a"])
        Verify(mock, 1).make(returning: Int.self, .value("a"))
        Verify(mock, .never).make(returning: Int.self, .value(2))
        #expect(Calls(mock).make(returning: String.self, Parameter<String>.any).arguments == ["a"])
        VerifyInOrder { order in
            order.expect(mock).make(returning: Int.self, .value("a"))
            order.expect(mock).make(returning: String.self, .value("a"))
        }
        VerifyNoMoreInteractions(mock)
    }

    @Test func `generic results that differ only in shape take returning`() {
        let mock = ResultOverloadServiceMock()
        Given(mock).convert(returning: Double.self, .any).willReturn(1)
        Given(mock).convert(returning: [Double].self, .any).willReturn([2])
        let array: [Double] = mock.convert(1)
        #expect(array == [2])
        Verify(mock, 1).convert(returning: [Double].self, .value(1))
    }

    @Test func `subscripts that differ only in result type take returning`() {
        let mock = ResultOverloadServiceMock()
        var performed: [Int] = []
        Given(mock).subscriptGet(returning: String.self, .value(1)).willReturn("one")
        Given(mock).subscriptGet(returning: Int.self, .value(1)).willReturn(1)
        Given(mock).subscriptSet(returning: Int.self, .any, value: .any)
        Perform(mock).subscriptGet(returning: Int.self, .any) { performed.append($0) }

        let text: String = mock[1]
        let number: Int = mock[1]
        mock[2] = 3
        #expect(text == "one")
        #expect(number == 1)
        #expect(performed == [1])
        Verify(mock, 1).subscriptGet(returning: String.self, .value(1))
        Verify(mock, 1).subscriptSet(returning: Int.self, .value(2), value: .value(3))
        Verify(mock, .never).subscriptSet(returning: String.self, .any, value: .any)
        #expect(Calls(mock).subscriptGet(returning: Int.self, .any).arguments == [1])
        VerifyInOrder { order in
            order.expect(mock).subscriptGet(returning: String.self, .value(1))
            order.expect(mock).subscriptGet(returning: Int.self, .value(1))
        }
    }

    @Test func `generic and noncopyable subscripts that differ only in result type take returning`() {
        let mock = ResultOverloadServiceMock()
        Given(mock).subscriptGet(returning: String.self, key: .value("a")).willReturn("one")
        Given(mock).subscriptGet(returning: Int.self, key: .value("a")).willReturn(1)
        let number: Int = mock[key: "a"]
        #expect(number == 1)
        Verify(mock, 1).subscriptGet(returning: Int.self, key: .value("a"))
        Verify(mock, .never).subscriptGet(returning: String.self, key: .value("a"))

        Given(mock).subscriptGet(returning: ResultOverloadToken.self, token: .any).willProduce { ResultOverloadToken(raw: 2) }
        Given(mock).subscriptGet(returning: Int.self, token: .any).willReturn(3)
        let token: ResultOverloadToken = mock[token: 0]
        #expect(token.raw == 2)
        Verify(mock, 1).subscriptGet(returning: ResultOverloadToken.self, token: ())
        Verify(mock, .never).subscriptGet(returning: Int.self, token: .any)
    }

    @Test func `a generic result can be named when stubbing an error`() async throws {
        let mock = GenericResultFailureServiceMock()
        Given(mock).load(returning: String.self, .any).willThrow(ResultOverloadFailure())
        Given(mock).loadLater(returning: String.self, .any).willThrow(ResultOverloadFailure())
        Given(mock).subscriptGet(returning: String.self, .any).willThrow(ResultOverloadFailure())

        #expect(throws: ResultOverloadFailure()) { let _: String = try mock.load(1) }
        await #expect(throws: ResultOverloadFailure()) { let _: String = try await mock.loadLater(1) }
        #expect(throws: ResultOverloadFailure()) { let _: String = try mock[1] }

        Given(mock).load(.any).willReturn(2)
        #expect(try mock.load(1) == 2)
    }
}
