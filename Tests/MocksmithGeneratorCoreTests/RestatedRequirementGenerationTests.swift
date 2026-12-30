import Testing

struct RestatedRequirementGenerationTests {
    private static let overloads = """
    generated helpers for this requirement conflict with another requirement; overloads must differ in parameter labels, \
    recorded parameter types, or only in return type
    """

    @Test(arguments: [
        ("func load() -> Int; func load() async -> Int", overloads),
        ("func load(_ values: [Int]); func load(_ values: Int...)", overloads),
        (
            "var load: Int { get }; func load() -> Int",
            "generated helpers for this requirement conflict with a property or method of the same name; rename one of them"
        )
    ])
    func `inherited overloads with identical helpers are diagnosed`(requirements: String, message: String) throws {
        let fixture = GeneratorFixture(["App/Child.swift": """
        protocol Parent { \(requirements) }
        @Mockable protocol Child: Parent {}
        """])

        #expect(try fixture.failure() == .init(location: "App/Child.swift:2:1", message: message + "; 'Child' inherits this from 'Parent'"))
    }

    @Test func `a requirement restated with backticks keeps the weakest effects`() throws {
        let fixture = GeneratorFixture(["App/Child.swift": """
        struct Key {}
        protocol Parent { func load<Value>(for key: `Key`, as type: Value.Type) async throws -> [`Value`] }
        @Mockable protocol Child: Parent { func `load`<`Item`>(`for` key: Key, as type: Item.Type) -> [Item] }
        """])

        let generated = try fixture.generate()
        #expect(generated.contains("    func `load`<`Item`>(`for` key: Key, as type: Item.Type) -> [Item] {"))
        #expect(!generated.contains("    func load<"))
    }
}
