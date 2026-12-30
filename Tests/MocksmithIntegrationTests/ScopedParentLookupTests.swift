import ExternalHiddenProtocols
import protocol ExternalVisibleProtocols.ExternalScoped
import Mocksmith
import MocksmithTesting
import Testing

@Mockable protocol ScopedImportChild: ExternalScoped {}

@Test private func `a scoped import has priority over an unscoped one`() {
    let mock = ScopedImportChildMock()
    Given(mock).scoped().willReturn(1)
    #expect(mock.scoped() == 1)
}
