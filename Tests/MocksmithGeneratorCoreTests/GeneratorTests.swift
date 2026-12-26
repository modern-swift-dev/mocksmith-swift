import Foundation
import MocksmithGeneratorCore
import Testing

struct GeneratorTests {
    /// A cache hit skips the validation that finds warnings, so they come from the cache.
    @Test func `reports warnings again on cache hits`() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Service.swift")
        try Data("import Mocksmith\n\n@Mockable protocol Service {\n    init(defaults: Int)\n}\n".utf8).write(to: source)
        let cache = directory.appendingPathComponent("cache.json")
        let arguments = try Arguments([
            "--output-directory", directory.appendingPathComponent("Generated").path, "--cache", cache.path,
            "--target-module", "App", "--output", source.path, "Service.generated.swift", "--module", "App", source.path
        ])

        let first = try generate(arguments)
        let cached = try Data(contentsOf: cache)
        let second = try generate(arguments)

        #expect(first.map(\.location.path) == [source.path])
        #expect(first.map(\.location.line) == [3])
        #expect(first.first?.message.contains("configuration initializer omitted") == true)
        #expect(second == first)
        #expect(try Data(contentsOf: cache) == cached)
    }
}
