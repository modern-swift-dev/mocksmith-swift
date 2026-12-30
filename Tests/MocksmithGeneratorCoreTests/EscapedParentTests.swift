import Foundation
import MocksmithGeneratorCore
import Testing

struct EscapedParentTests {
    /// The parents are in files that are only parsed when their names are looked up.
    @Test(arguments: [
        ("Parent", "`Parent`"),
        ("`Parent`", "Parent"),
        ("`Parent`", "Library.`Parent`"),
        ("`Raw Parent`", "`Raw Parent`"),
        ("`Raw Parent`", "`Library`.`Raw Parent`"),
        ("`v1.0 \"beta\"`", "`v1.0 \"beta\"`")
    ])
    func `finds a parent in another file whichever side uses backticks`(declared: String, inherited: String) throws {
        let generated = try generatedSource(files: [
            "App": "import Library\nimport Mocksmith\n@Mockable protocol Child: \(inherited) {}\n",
            "Library": "public protocol \(declared) { func fromParent() -> Int }\n"
        ])
        #expect(generated.contains("class ChildMock: "))
        #expect(generated.contains("func fromParent() -> Int"))
    }

    @Test func `finds a composition alias whose name needs backticks`() throws {
        let generated = try generatedSource(files: [
            "App": "import Library\nimport Mocksmith\n@Mockable protocol Child: `Both Parents` {}\n",
            "Library": "public protocol First { func first() }\npublic protocol Second { func second() }\npublic typealias`Both Parents` = First & `Second`\n"
        ])
        #expect(generated.contains("func first()"))
        #expect(generated.contains("func second()"))
    }

    @Test func `a requirement spelled with and without backticks is mocked once`() throws {
        let generated = try generatedSource(files: [
            "App": "import Library\nimport Mocksmith\n@Mockable protocol Child: Parent {\n    associatedtype `Item`\n    func `load`(`for`: Int)\n}\n",
            "Library": "public protocol Parent {\n    associatedtype Item\n    func load(for: Int)\n}\n"
        ])
        #expect(generated.contains("class ChildMock<_Mock_Item>: "))
        #expect(generated.components(separatedBy: "typealias ").count == 2)
        #expect(!generated.contains("func load("))
    }

    /// Generates the mocks of the `App` module, whose sources are one file per module.
    private func generatedSource(files: [String: String]) throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("Generated")
        var values = [
            "--output-directory", output.path, "--cache", directory.appendingPathComponent("cache.json").path, "--target-module", "App",
            "--output", directory.appendingPathComponent("App.swift").path, "App.generated.swift"
        ]
        for (module, source) in files.sorted(by: { $0.key < $1.key }) {
            let file = directory.appendingPathComponent("\(module).swift")
            try Data(source.utf8).write(to: file)
            values += ["--module", module, file.path]
        }
        _ = try generate(Arguments(values))
        return try String(contentsOf: output.appendingPathComponent("App.generated.swift"), encoding: .utf8)
    }
}
