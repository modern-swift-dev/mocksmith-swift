import Testing

/// Xcode gives build tool plugins no package sources and no custom module names,
/// so an error about a parent the generator cannot read names those limits.
struct UnreadableParentTests {
    @Test(arguments: ["Parent", "Services.Parent"])
    func `names the Xcode project limits when a parent has no readable source`(parent: String) throws {
        let failure = try #require(try GeneratorFixture([
            "App/Child.swift": "import Mocksmith\nimport Services\n@Mockable protocol Child: \(parent) {}\n"
        ]).failure())

        #expect(failure.location.hasPrefix("App/Child.swift:"))
        #expect(failure.message.contains("'\(parent)'"))
        #expect(failure.message.hasSuffix(
            "binary, SDK, and precompiled modules are unsupported; in an Xcode project, so are package products and targets with a custom module name"
        ))
    }

    @Test(arguments: ["Parent", "Core.Parent"])
    func `a syntax error elsewhere in the parent's file is named`(parent: String) throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\n@Mockable protocol Child: \(parent) {}",
            "Core/Parent.swift": "public struct Unclosed {\npublic protocol Parent { func load() }"
        ])

        #expect(try fixture.failure() == .init(
            location: "App/Child.swift:2:27",
            message: "cannot resolve inherited protocol '\(parent)' of 'Child' because of a syntax error in its file (Parent.swift:2)"
        ))
        fixture.sources["Core/Parent.swift"] = "public struct Closed {}\npublic protocol Parent { func load() }"
        #expect(try fixture.generate().contains("func load()"))
    }
}
