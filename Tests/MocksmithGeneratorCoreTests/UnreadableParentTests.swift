import Foundation
import MocksmithGeneratorCore
import Testing

/// Xcode gives build tool plugins no package sources and no custom module names,
/// so an error about a parent the generator cannot read names those limits.
struct UnreadableParentTests {
    @Test(arguments: ["Parent", "Services.Parent"])
    func `names the Xcode project limits when a parent has no readable source`(parent: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("App.swift")
        try Data("import Mocksmith\nimport Services\n@Mockable protocol Child: \(parent) {}\n".utf8).write(to: source)
        let arguments = try Arguments([
            "--output-directory", directory.appendingPathComponent("Generated").path,
            "--target-module", "App", "--output", source.path, "App.generated.swift", "--module", "App", source.path
        ])

        let error = #expect(throws: GeneratorError.self) { try generate(arguments) }
        guard case let .source(location, message) = error else {
            Issue.record("expected a source error, got \(String(describing: error))")
            return
        }

        #expect(location.path == source.path)
        #expect(message.contains("'\(parent)'"))
        #expect(message.hasSuffix(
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
