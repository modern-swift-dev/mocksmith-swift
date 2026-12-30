import Testing

struct FixedAssociatedTypeGenerationTests {
    @Test func `a fixed type keeps the meaning it has where it was fixed`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": """
            import Core
            struct User {}
            @Mockable protocol Child: Repository where Entity == User { func get() -> User }
            """,
            "Core/Repository.swift": """
            struct User {}
            public protocol Repository { associatedtype Entity; func get() throws -> Entity; func other() -> Entity }
            """
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("final class ChildMock: Child"))
        #expect(generated.contains("typealias Entity = User\n"))
        #expect(generated.contains("    func get() -> User"))
        #expect(generated.contains("    func other() -> User"))
        #expect(generated.components(separatedBy: "    func get(").count == 2)
    }

    @Test func `associated types with backticks are bound by either spelling`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": """
            import Core
            @Mockable protocol Child: Parent where First == Second, Second == Int {
                typealias Item = String
                var ids: [Int] { get }
            }
            """,
            "Core/Parent.swift": """
            public protocol Parent {
                associatedtype `Item`
                associatedtype `Raw ID`
                associatedtype `First`
                associatedtype Second
                var ids: [`Raw ID`] { get }
                func load(_ first: First, _ second: `Second`) -> Item
            }
            """
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("class ChildMock: Child"))
        #expect(generated.contains("typealias `Item` = String\n"))
        #expect(generated.contains("typealias `Raw ID` = Int\n"))
        #expect(generated.contains("    func load(_ first: Int, _ second: Int) -> String {"))

        fixture.sources["App/Child.swift"] = "import Core\n@Mockable protocol Child: Parent { var ids: IDs { get } }\ntypealias IDs = [Int]"
        #expect(try fixture.failure()?.message.hasSuffix("such as 'where `Raw ID` == …'") == true)
    }

    @Test func `a narrowing that does not determine the associated type is diagnosed`() throws {
        let fixture = GeneratorFixture(["App/Child.swift": """
        protocol Parent { associatedtype ID: Hashable; var names: [ID: String] { get } }
        @Mockable protocol Child: Parent { var names: Names { get } }
        typealias Names = [Int: String]
        """])

        #expect(try fixture.failure() == .init(
            location: "App/Child.swift:2:1",
            message: """
            cannot mock 'Child': property 'names' is declared as '[ID: String]' and as 'Names'; \
            fix the associated type with a requirement such as 'where ID == …'
            """
        ))
        fixture.sources["App/Child.swift"] = """
        protocol Parent { associatedtype ID: Hashable; var names: [ID: String] { get } }
        @Mockable protocol Child: Parent where ID == Int { var names: Names { get } }
        typealias Names = [Int: String]
        """
        #expect(try fixture.generate().contains("typealias ID = Int"))
    }

    @Test func `an alias keeps the meaning it has where it was declared`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": """
            import Core
            struct User {}
            typealias Users = [User]
            protocol Local {
                associatedtype Entity
                var entity: Entity { get }
                func save(_ users: Users)
                func save(_ users: [Core.User])
            }
            @Mockable protocol Child: Parent, Local { var entity: Int { get } }
            """,
            "Core/Parent.swift": """
            public struct User {}
            public struct Entity {}
            public typealias Users = [User]
            public typealias Entities = [Entity]
            public protocol Parent { func save(_ users: Users); func save(_ entities: Entities) }
            """
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("typealias Entity = Int\n"))
        #expect(generated.contains("    func save(_ users: Users) {"))
        #expect(generated.contains("    func save(_ users: [Core.User]) {"))
        #expect(generated.contains("    func save(_ entities: Entities) {"))
        #expect(!generated.contains("Core.Users"))
    }

    /// Swift would warn about a cast to `any Error`, which always succeeds.
    @Test(arguments: ["any Error", "(any Error)", "any Swift.Error", "any Swift::Error"])
    func `a typed error fixed to any error is rethrown without a cast`(error: String) throws {
        let fixture = GeneratorFixture(["App/Child.swift": """
        protocol Parent { associatedtype Failure: Error; func load() throws(Failure) -> Int }
        @Mockable protocol Child: Parent where Failure == \(error) {}
        """])

        #expect(try !fixture.generate().contains("error as"))
    }

    @Test(arguments: ["Measure", "[Measure]"])
    func `a property whose alias cannot be read is left to the compiler`(type: String) throws {
        let fixture = GeneratorFixture(["App/Child.swift": """
        import Binary
        struct Pair<First, Second> {}
        protocol Parent { associatedtype ID; var pair: Pair<ID, Double> { get } }
        @Mockable protocol Child: Parent { var pair: Pair<ID, \(type)> { get } }
        """])

        #expect(try fixture.generate().contains("    var pair: Pair<_Mock_ID, \(type)>"))
    }
}
