import Foundation
import MocksmithGeneratorCore
import Testing

/// Parents are found however the source spells the import of their module.
struct ImportedModuleNameTests {
    @Test(arguments: [
        (module: "External", code: "import External", parent: "Parent"),
        (module: "External", code: "import `External`", parent: "Parent"),
        (module: "External", code: "import `External`", parent: "External.Parent"),
        (module: "External", code: "import External", parent: "`External`.Parent"),
        (module: "Données", code: "import Données", parent: "Parent"),
        (module: "Données", code: "import `Données`", parent: "Données.Parent"),
        (module: "External", code: "@_spi(\n    Testing\n) import External", parent: "Parent"),
        (module: "External", code: "let regex = #/ /* /#\nimport External", parent: "Parent"),
        (module: "External", code: "let quote = #\"\"\"#\nimport External", parent: "Parent")
    ])
    func `resolves a parent through any import form`(module: String, code: String, parent: String) throws {
        let generated = try generatedSource(modules: [
            "App": "\(code)\nimport Mocksmith\n@Mockable protocol Child: \(parent) {}\n",
            module: "public protocol Parent {\n    func inherited() -> Int\n}\n"
        ])

        #expect(generated.contains("class ChildMock:"))
        #expect(generated.contains("func inherited() -> Int"))
    }

    @Test func `resolves a parent through a reexport written with backticks`() throws {
        let generated = try generatedSource(modules: [
            "App": "import Umbrella\nimport Mocksmith\n@Mockable protocol Child: Parent {}\n",
            "Umbrella": "@_exported import `External`\n",
            "External": "public protocol Parent {\n    func inherited() -> Int\n}\n"
        ])

        #expect(generated.contains("func inherited() -> Int"))
    }

    /// Generates the mocks of the module `App`, which has one source file.
    private func generatedSource(modules: [String: String]) throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("Generated")
        var arguments = [
            "--output-directory", output.path, "--cache", directory.appendingPathComponent("cache.json").path,
            "--target-module", "App", "--output", directory.appendingPathComponent("App.swift").path, "App.generated.swift"
        ]
        for (name, source) in modules.sorted(by: { $0.key < $1.key }) {
            let file = directory.appendingPathComponent("\(name).swift")
            try Data(source.utf8).write(to: file)
            arguments += ["--module", name, file.path]
        }

        _ = try generate(Arguments(arguments))
        return try String(contentsOf: output.appendingPathComponent("App.generated.swift"), encoding: .utf8)
    }
}
