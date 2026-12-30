import Mocksmith
import MocksmithTesting
import Testing

@Mockable protocol ExplicitlyCopyable: Copyable, Escapable {
    func value() -> Int
}

@Mockable protocol QualifiedMarkers: Swift.Copyable, Swift.Escapable, Swift.Sendable {
    func value() -> Int
}

@Mockable(.macro) private protocol ExplicitlyCopyableMacro: Copyable, Swift.Escapable {
    func value() -> Int
}

@Mockable((.macro)) private protocol QualifiedNoncopyableMacro: ~Swift.Copyable {
    func value() -> Int
}

@Mockable protocol QualifiedNoncopyable: ~Swift.Copyable {
    func value() -> Int
}

@Test private func `a protocol can state that it is copyable and escapable`() {
    let plugin = ExplicitlyCopyableMock()
    Given(plugin).value().willReturn(1)
    #expect(plugin.value() == 1)

    let qualified = QualifiedMarkersMock()
    Given(qualified).value().willReturn(2)
    #expect(qualified.value() == 2)

    let macro = ExplicitlyCopyableMacroMock()
    Given(macro).value().willReturn(3)
    #expect(macro.value() == 3)
}

@Test private func `a protocol of a type inside a function can be mocked`() {
    enum Scope {
        @Mockable(.macro) protocol Local {
            func value() -> Int
        }
    }
    let mock = Scope.LocalMock()
    Given(mock).value().willReturn(1)
    #expect(mock.value() == 1)
}

@Test private func `a marker can be written with its module`() {
    let plugin = QualifiedNoncopyableMock()
    Given(plugin).value().willReturn(1)
    #expect(plugin.value() == 1)

    let macro = QualifiedNoncopyableMacroMock()
    Given(macro).value().willReturn(2)
    #expect(macro.value() == 2)
}
