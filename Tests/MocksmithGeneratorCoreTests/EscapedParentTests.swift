import Foundation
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
        let generated = try GeneratorFixture([
            "App/Child.swift": "import Library\nimport Mocksmith\n@Mockable protocol Child: \(inherited) {}\n",
            "Library/Parents.swift": "public protocol \(declared) { func fromParent() -> Int }\n"
        ]).generate()
        #expect(generated.contains("class ChildMock: "))
        #expect(generated.contains("func fromParent() -> Int"))
    }

    @Test func `finds a composition alias whose name needs backticks`() throws {
        let generated = try GeneratorFixture([
            "App/Child.swift": "import Library\nimport Mocksmith\n@Mockable protocol Child: `Both Parents` {}\n",
            "Library/Parents.swift": "public protocol First { func first() }\npublic protocol Second { func second() }\npublic typealias`Both Parents` = First & `Second`\n"
        ]).generate()
        #expect(generated.contains("func first()"))
        #expect(generated.contains("func second()"))
    }

    @Test func `a requirement spelled with and without backticks is mocked once`() throws {
        let generated = try GeneratorFixture([
            "App/Child.swift": "import Library\nimport Mocksmith\n@Mockable protocol Child: Parent {\n    associatedtype `Item`\n    func `load`(`for`: Int)\n}\n",
            "Library/Parents.swift": "public protocol Parent {\n    associatedtype Item\n    func load(for: Int)\n}\n"
        ]).generate()
        #expect(generated.contains("class ChildMock<_Mock_Item>: "))
        #expect(generated.components(separatedBy: "typealias ").count == 2)
        #expect(!generated.contains("func load("))
    }
}
