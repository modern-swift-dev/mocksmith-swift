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
        let generated = try GeneratorFixture([
            "App/Child.swift": "\(code)\nimport Mocksmith\n@Mockable protocol Child: \(parent) {}\n",
            "\(module)/Parent.swift": "public protocol Parent {\n    func inherited() -> Int\n}\n"
        ]).generate()

        #expect(generated.contains("class ChildMock:"))
        #expect(generated.contains("func inherited() -> Int"))
    }

    @Test func `resolves a parent through a reexport written with backticks`() throws {
        let generated = try GeneratorFixture([
            "App/Child.swift": "import Umbrella\nimport Mocksmith\n@Mockable protocol Child: Parent {}\n",
            "Umbrella/Exports.swift": "@_exported import `External`\n",
            "External/Parent.swift": "public protocol Parent {\n    func inherited() -> Int\n}\n"
        ]).generate()

        #expect(generated.contains("func inherited() -> Int"))
    }
}
