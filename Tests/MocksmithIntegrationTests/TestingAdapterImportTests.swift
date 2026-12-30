import MocksmithTesting

@Mockable
protocol AdapterOnlyService {
    func value() -> Int
}

/// The adapter's default source locations expand a Swift Testing macro in this
/// file, which imports only the adapter.
@Test func `testing adapter needs no other import`() {
    let service = AdapterOnlyServiceMock()
    Given(service).value().willReturn(1)

    #expect(service.value() == 1)
    Verify(service, 1).value()
}
