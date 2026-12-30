import ExternalChildProtocols
import ExternalHiddenProtocols
import ExternalVisibleProtocols
import Mocksmith
import MocksmithTesting
import Testing

@Mockable protocol ExportedInAnotherFileChild: ExternalReexported {}
@Mockable protocol QualifiedReexportChild: ExternalChildProtocols.ExternalBaseProtocol {}
@Mockable protocol InternalNameChild: ExternalOverlapping {}
@Mockable protocol PrivateNameChild: ExternalFileShadowed {}
@Mockable protocol UserActorChild: Actor {}

@Test private func `parents resolve to the protocols Swift finds`() {
    let exported = ExportedInAnotherFileChildMock()
    Given(exported).reexported().willReturn(1)
    #expect(exported.reexported() == 1)

    let qualified = QualifiedReexportChildMock()
    Given(qualified).baseValue(.value(2)).willReturn("two")
    #expect(qualified.baseValue(2) == "two")

    let overlapping = InternalNameChildMock()
    Given(overlapping).visible().willReturn(3)
    #expect(overlapping.visible() == 3)

    let shadowed = PrivateNameChildMock()
    Given(shadowed).imported().willReturn(4)
    #expect(shadowed.imported() == 4)

    let actor = UserActorChildMock()
    Given(actor).act().willReturn(5)
    #expect(actor.act() == 5)
}
