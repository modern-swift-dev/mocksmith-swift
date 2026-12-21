import Foundation
import MocksmithGeneratorCore
import Testing

struct ArgumentsTests {
    @Test func parsesModulesAndDefaultsTheCacheNextToTheOutput() throws {
        let arguments = try Arguments([
            "--output-directory", "/out", "--target-module", "App",
            "--module", "App", "/a.swift", "/b.swift", "--module", "Dependency", "/c.swift"
        ])
        #expect(arguments.outputDirectory.path == "/out")
        #expect(arguments.cache.path == "/out.cache.json")
        #expect(arguments.targetModule == "App")
        #expect(arguments.modules.map(\.name) == ["App", "Dependency"])
        #expect(arguments.modules.map(\.paths) == [["/a.swift", "/b.swift"], ["/c.swift"]])
    }

    @Test func readsAResponseFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("--output-directory\n/out\n--cache\n/cache.json\n--target-module\nApp\n--module\nApp\n/a.swift\n".utf8).write(to: file)
        let arguments = try Arguments(["@\(file.path)"])
        #expect(arguments.cache.path == "/cache.json")
        #expect(arguments.modules.map(\.paths) == [["/a.swift"]])
    }

    @Test func parsesOutputFileNamesChosenByThePlugin() throws {
        let arguments = try Arguments([
            "--output-directory", "/out", "--target-module", "App",
            "--output", "/a.swift", "a.1.generated.swift", "--output", "/b.swift", "b.2.generated.swift",
            "--module", "App", "/a.swift", "/b.swift"
        ])
        #expect(arguments.outputs.map(\.source) == ["/a.swift", "/b.swift"])
        #expect(arguments.outputs.map(\.fileName) == ["a.1.generated.swift", "b.2.generated.swift"])
        #expect(throws: GeneratorError.self) {
            try Arguments(["--output-directory", "/out", "--target-module", "App", "--module", "App", "/a.swift", "--output", "/a.swift"])
        }
    }

    @Test func rejectsATargetWithoutSources() {
        #expect(throws: GeneratorError.self) {
            try Arguments(["--output-directory", "/out", "--target-module", "App", "--module", "Other", "/a.swift"])
        }
    }
}
