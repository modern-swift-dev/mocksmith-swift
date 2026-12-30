import Mocksmith
import MocksmithTesting
import Testing

struct OverloadToken: ~Copyable { let raw: Int }
struct OverloadSocket: ~Copyable { let raw: Int }

@Mockable protocol NoncopyableOverloadService {
    init()
    @MockNoncopyable init(token: consuming OverloadToken)
    @MockNoncopyable init(socket: consuming OverloadSocket)

    @MockNoncopyable subscript(name name: String) -> OverloadToken { get set }
    @MockNoncopyable subscript(index index: Int) -> OverloadToken { get set }

    @MockNoncopyable func make() -> OverloadToken
    @MockNoncopyable func make() -> OverloadSocket
    func make() -> Int

    @MockNoncopyable func open(_ path: String) -> OverloadToken
    @MockNoncopyable func open(_ descriptor: Int) -> OverloadSocket
}

@Mockable protocol GenericInitializerOverloadService {
    // The explicit spelling and the opaque one name their type parameters differently.
    // swiftformat:disable:next opaqueGenericParameters
    init<T: ~Copyable>(_ value: consuming T, count: Int)
    init(_ value: borrowing some ~Copyable)
}

struct NoncopyableOverloadTests {
    @Test func `initializers with different labels are verified separately`() {
        let token = NoncopyableOverloadServiceMock(token: OverloadToken(raw: 1))
        Verify(token, 1).initializer(token: ())
        Verify(token, .never).initializer(socket: ())
        Verify(token, .never).initializer()

        let plain = NoncopyableOverloadServiceMock()
        Verify(plain, 1).initializer()
        Verify(plain, .never).initializer(token: ())
    }

    @Test func `subscripts with different labels are stubbed and verified separately`() {
        let mock = NoncopyableOverloadServiceMock()
        Given(mock).subscriptGet(name: .value("a")).willProduce { OverloadToken(raw: 1) }
        Given(mock).subscriptGet(index: .value(2)).willProduce { OverloadToken(raw: 2) }
        Given(mock).subscriptSet(index: .any, value: .any)
        #expect(mock[name: "a"].raw == 1)
        #expect(mock[index: 2].raw == 2)
        #expect(mock[index: 2].raw == 2)
        mock[index: 3] = OverloadToken(raw: 3)

        Verify(mock, 1).subscriptGet(name: ())
        Verify(mock, 2).subscriptGet(index: ())
        Verify(mock, .never).subscriptSet(name: ())
        VerifyInOrder { order in
            order.expect(mock).subscriptGet(name: ())
            order.expect(mock).subscriptGet(index: ())
            order.expect(mock).subscriptGet(index: ())
            order.expect(mock).subscriptSet(index: ())
        }
    }

    @Test func `methods with different results are stubbed and verified separately`() {
        let mock = NoncopyableOverloadServiceMock()
        Given(mock).make(returning: OverloadToken.self).willProduce { OverloadToken(raw: 1) }
        Given(mock).make(returning: OverloadSocket.self).willProduce { OverloadSocket(raw: 2) }
        Given(mock).make(returning: Int.self).willReturn(3)
        Given(mock).open(returning: OverloadToken.self, .value("path")).willProduce { OverloadToken(raw: 4) }
        Given(mock).open(returning: OverloadSocket.self, .value(5)).willProduce { OverloadSocket(raw: 5) }

        let token: OverloadToken = mock.make()
        let socket: OverloadSocket = mock.make()
        #expect([token.raw, socket.raw, mock.make()] == [1, 2, 3])
        #expect(mock.open("path").raw == 4)
        #expect(mock.open(5).raw == 5)

        Verify(mock, 1).make(returning: OverloadToken.self)
        Verify(mock, 1).make(returning: OverloadSocket.self)
        Verify(mock, 1).make(returning: Int.self)
        Verify(mock, 1).open(returning: OverloadToken.self)
        Verify(mock, 1).open(returning: OverloadSocket.self)
    }

    @Test func `generic initializers with different labels are verified separately`() {
        let mock = GenericInitializerOverloadServiceMock(OverloadToken(raw: 1), count: 2)
        Verify(mock, 1).initializer(tType: OverloadToken.self, count: ())
        Verify(mock, .never).initializer(valueType: OverloadToken.self)
    }
}
