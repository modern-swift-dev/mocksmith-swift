import ExternalChildProtocols
import Foundation
import Mocksmith
import MocksmithTesting
import Testing

struct AccessLevelTests {
    @Test func `public mocks compile with internal imports by default`() {
        let direct = PublicDirectServiceMock()
        Given(direct).value(.any).willReturn(1)
        #expect(direct.value(2) == 1)

        let date = Date(timeIntervalSince1970: 0)
        let inherited = PublicInheritedServiceMock()
        Given(inherited).next(after: .value(date)).willReturn(ExternalAppointment(date: date))
        #expect(inherited.next(after: date) == ExternalAppointment(date: date))

        let package = PackageInheritedServiceMock()
        Given(package).next(after: .any).willReturn(ExternalAppointment(date: date))
        #expect(package.next(after: date) == ExternalAppointment(date: date))
    }

    @Test func `internal mocks do not repeat public imports`() {
        let mock = InternalServiceMock()
        let date = Date(timeIntervalSince1970: 0)
        Given(mock).date(.any).willReturn(date)
        #expect(mock.date(1) == date)
        Verify(mock, dailyCalls(since: Date())).date(.any)
    }

    @Test(.isolatedStaticMocks) func `macro mocks take the access of an enclosing extension`() {
        let mock = PublicNamespace.ServiceMock()
        let value = MockState(mock).value(initial: 1)
        mock.value = 2
        #expect(value.value == 2)
        Given(PublicNamespace.ServiceMock.self).make(.any).willReturn(3)
        #expect(PublicNamespace.ServiceMock.make(1) == 3)

        let package = PublicNamespace.PackageServiceMock()
        Given(package).value(.any).willReturn(4)
        #expect(package.value(1) == 4)

        let hidden = PublicNamespace.InternalServiceMock()
        Given(hidden).value(.any).willReturn(5)
        #expect(hidden.value(1) == 5)
    }

    @Test func `SPI protocols have SPI mocks`() {
        let mock = SPIServiceMock()
        Given(mock).value(.any).willReturn(1)
        #expect(mock.value(2) == 1)

        let macro = MacroSPIServiceMock()
        Given(macro).value(.any).willReturn(1)
        #expect(macro.value(2) == 1)

        let inherited = InheritedSPIServiceMock()
        Given(inherited).value(.any).willReturn(1)
        #expect(inherited.value(2) == 1)
    }

    private struct Secret: Equatable {}

    @Mockable(.macro) private protocol SecretService {
        init(secret: Secret)
        var secret: Secret { get set }
        static func make(_ secret: Secret) -> Secret
        func echo(_ secret: Secret) throws -> Secret
        subscript(_ secret: Secret) -> Secret { get }
    }

    @Test func `private nested protocols can use private sibling types`() throws {
        let mock = SecretServiceMock(secret: Secret())
        Given(mock).echo(.any).willReturn(Secret())
        #expect(try mock.echo(Secret()) == Secret())
        Verify(mock, 1).initializer(secret: .value(Secret()))
        Verify(mock, 1).echo(.value(Secret()))
        VerifyInOrder { order in
            order.expect(mock).initializer(secret: .any)
            order.expect(mock).echo(.any)
        }
    }
}
