import Foundation
import Mocksmith
import MocksmithTesting
import Testing

@Mockable @objc protocol ObjectiveCObjectService: NSObjectProtocol {
    init()
    init(seed: Int)
    init?(name: String)

    var description: String { get }
    var debugDescription: String { get }
    var hash: Int { get }
    func isEqual(_ object: Any?) -> Bool
    func copy() -> Any

    @objc optional subscript(_ index: Int) -> String { get set }
    @objc optional func title(_ index: Int) -> String?
    /// Its own selector keeps this from replacing the inherited method.
    @objc(isEqualToNumber:) func isEqual(_ number: Int) -> Bool
}

@Mockable(.macro) @objc protocol MacroObjectiveCObjectService: NSObjectProtocol {
    init()
    init(seed: Int)
    init?(name: String)

    var description: String { get }
    var debugDescription: String { get }
    var hash: Int { get }
    func isEqual(_ object: Any?) -> Bool
    func copy() -> Any

    @objc optional subscript(_ index: Int) -> String { get set }
    @objc optional func title(_ index: Int) -> String?
    /// Its own selector keeps this from replacing the inherited method.
    @objc(isEqualToNumber:) func isEqual(_ number: Int) -> Bool
}

/// Types that hide the ones an Objective-C mock needs.
enum ObjectiveCNameScope {
    enum Foundation {}
    final class NSObject {}

    @Mockable(.macro) @objc protocol Service: NSObjectProtocol {
        func title(_ index: Int) -> String
    }
}

@Mockable @objc protocol FailableObjectService: NSObjectProtocol {
    init?()
    var className: String { get }
    @objc(performSelector:) func perform(_ selector: Selector!) -> Unmanaged<AnyObject>!
}

@Mockable(.macro) @objc protocol MacroFailableObjectService: NSObjectProtocol {
    init?()
    var className: String { get }
}

@Mockable protocol ThrowingObjectService: NSObjectProtocol {
    init() throws
    func perform(_ selector: Selector!) -> Unmanaged<AnyObject>!
}

@Mockable protocol AsyncObjectService: NSObjectProtocol {
    init() async throws
}

@Mockable @MainActor protocol AsyncObjectChild: AsyncObjectService {}

@MainActor protocol ObjectiveCParent: NSObjectProtocol {
    init(seed: Int)
    var description: String { get }
}

/// Inherits its Objective-C requirements, which only the plugin can resolve.
@Mockable @MainActor protocol ObjectiveCChild: ObjectiveCParent {
    var hash: Int { get }
}

struct ObjectiveCObjectTests {
    @Test func `initializers call the superclass and are recorded`() {
        let seeded = ObjectiveCObjectServiceMock(seed: 1)
        Verify(seeded, 1).initializer(seed: .value(1))
        Verify(ObjectiveCObjectServiceMock(), 1).initializer()
        Verify(ObjectiveCObjectServiceMock(defaults: .void), 1).initializer()
        #expect(ObjectiveCObjectServiceMock(name: "a").map { Calls($0).initializer(name: .any).arguments } == ["a"])

        let configured = ObjectiveCObjectServiceMock(seed: 2) { Given($0).hash.willReturn(3) }
        #expect(configured.hash == 3)
        Verify(configured, 1).initializer(seed: .value(2))

        Verify(MacroObjectiveCObjectServiceMock(seed: 1), 1).initializer(seed: .value(1))
        Verify(MacroObjectiveCObjectServiceMock(), 1).initializer()
    }

    @Test func `requirements that match NSObject members are stubbed`() {
        let mock = ObjectiveCObjectServiceMock()
        Given(mock).description.willReturn("stubbed")
        Given(mock).debugDescription.willReturn("debug")
        Given(mock).hash.willReturn(7)
        Given(mock).isEqual(Parameter<Any?>.any).willReturn(true)
        Given(mock).isEqual(Parameter<Int>.any).willReturn(false)
        Given(mock).copy().willReturn("copy")
        let object: NSObject = mock
        #expect(object.description == "stubbed")
        #expect(object.debugDescription == "debug")
        #expect(object.hash == 7)
        #expect(object.isEqual(NSObject()))
        #expect(mock.isEqual(1) == false)
        #expect(object.copy() as? String == "copy")
        Verify(mock, 1).description()

        let macro = MacroObjectiveCObjectServiceMock()
        Given(macro).description.willReturn("stubbed")
        Given(macro).isEqual(Parameter<Any?>.any).willReturn(true)
        let macroObject: NSObject = macro
        #expect(macroObject.description == "stubbed")
        #expect(macroObject.isEqual(NSObject()))
    }

    /// `NSObject.init()` cannot fail, so the initializer that overrides it cannot either.
    @Test func `initializers without parameters that could fail are recorded`() async throws {
        let failable: any FailableObjectService.Type = FailableObjectServiceMock.self
        let mock = try #require(failable.init() as? FailableObjectServiceMock)
        Verify(mock, 1).initializer()
        try Verify(#require(FailableObjectServiceMock(defaults: .void)), 1).initializer()
        Verify(MacroFailableObjectServiceMock(), 1).initializer()

        let throwing: any ThrowingObjectService.Type = ThrowingObjectServiceMock.self
        try Verify(#require(throwing.init() as? ThrowingObjectServiceMock), 1).initializer()
        try Verify(ThrowingObjectServiceMock { _ in }, 1).initializer()

        let asynchronous: any AsyncObjectService.Type = AsyncObjectServiceMock.self
        try Verify(#require(await asynchronous.init() as? AsyncObjectServiceMock), 1).initializer()
        Verify(AsyncObjectChildMock(), 1).initializer()
    }

    /// `NSObject` has a `className` only on macOS.
    @Test func `class names and performed selectors are stubbed`() {
        let mock = FailableObjectServiceMock()
        Given(mock).className.willReturn("Stubbed")
        Given(mock).perform(.any).willReturn(nil)
        let service: any FailableObjectService = mock
        #expect(service.className == "Stubbed")
        #expect(service.perform(#selector(NSObject.copy)) == nil)
        Verify(mock, 1).perform(.value(#selector(NSObject.copy)))

        let macro = MacroFailableObjectServiceMock()
        Given(macro).className.willReturn("Macro")
        #expect(macro.className == "Macro")

        let throwing = ThrowingObjectServiceMock()
        Given(throwing).perform(.any).willReturn(nil)
        let object: NSObject = throwing
        #expect(object.perform(#selector(NSObject.copy)) == nil)
    }

    @Test func `optional subscripts are stubbed`() {
        let mock = ObjectiveCObjectServiceMock()
        Given(mock).subscriptGet(.value(1)).willReturn("one")
        Given(mock).subscriptSet(.any, value: .any)
        let service: any ObjectiveCObjectService = mock
        #expect(service[1] == "one")
        mock[2] = "two"
        Verify(mock, 1).subscriptSet(.value(2), value: .value("two"))

        let macro = MacroObjectiveCObjectServiceMock()
        Given(macro).subscriptGet(.any).willReturn("one")
        let macroService: any MacroObjectiveCObjectService = macro
        #expect(macroService[1] == "one")
    }

    @Test func `types named like Foundation and NSObject do not disturb a mock`() {
        let mock = ObjectiveCNameScope.ServiceMock()
        Given(mock).title(.value(1)).willReturn("one")
        #expect(mock.title(1) == "one")
        #expect(mock.isKind(of: NSObject.self))
    }

    @Test @MainActor func `inherited Objective-C requirements are stubbed`() {
        let mock = ObjectiveCChildMock(seed: 1)
        Given(mock).description.willReturn("child")
        Given(mock).hash.willReturn(2)
        let object: NSObject = mock
        #expect(object.description == "child")
        #expect(object.hash == 2)
        Verify(mock, 1).initializer(seed: .value(1))
    }
}
