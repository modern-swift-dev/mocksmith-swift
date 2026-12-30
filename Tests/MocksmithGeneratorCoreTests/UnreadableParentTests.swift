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
}
