import Testing

/// The mock of a protocol that inherits `NSObjectProtocol` is a subclass of `NSObject`.
struct ObjectiveCParentTests {
    @Test(arguments: [
        "NSObjectProtocol",
        "ObjectiveC.NSObjectProtocol",
        "NSObjectProtocol & AnyObject",
        "AnyObject & NSObjectProtocol",
        "ObjectParent"
    ])
    func `an inherited object protocol is recognized in every form`(inherited: String) throws {
        let generated = try GeneratorFixture([
            "App/Child.swift": "import Foundation\n@Mockable protocol Child: \(inherited) { func load() }\n",
            "App/Parent.swift": "import Foundation\nprotocol ObjectParent: NSObjectProtocol {}\n"
        ]).generate()
        #expect(generated.contains("final class ChildMock: Foundation::NSObject, Child,"))
    }

    @Test func `a protocol whose name only ends like the object protocol is another one`() throws {
        let generated = try GeneratorFixture([
            "App/Child.swift": "@Mockable protocol Child: MyNSObjectProtocol {}\nprotocol MyNSObjectProtocol { func load() }\n"
        ]).generate()
        #expect(generated.contains("final class ChildMock: Child,"))
    }
}
