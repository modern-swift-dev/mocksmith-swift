import Testing

struct SelfConstraintGenerationTests {
    @Test(arguments: ["protocol Child: Base", "protocol Child where Self: Base"])
    func `a superclass constraint is diagnosed`(declaration: String) throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "@Mockable \(declaration) { func load() }",
            "App/Base.swift": "class Base {}"
        ])

        #expect(try fixture.failure()?.message == "superclass constraint 'Base' of protocol 'Child' is not supported")
        fixture.sources["App/Base.swift"] = "protocol Base { func base() }"
        #expect(try fixture.generate().contains("func base()"))
        fixture.sources["App/Base.swift"] = "open class Base {}"
        #expect(try fixture.failure()?.message == "superclass constraint 'Base' of protocol 'Child' is not supported")
    }

    @Test func `a superclass from an imported module is diagnosed`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\n@Mockable protocol Child where Self: Base { func load() }",
            "Core/Base.swift": "open class Base {}"
        ])

        #expect(try fixture.failure()?.message == "superclass constraint 'Base' of protocol 'Child' is not supported")
    }

    @Test func `a superclass is found whichever side uses backticks`() throws {
        for (declared, inherited) in [("`Base`", "Base"), ("Base", "`Base`")] {
            let fixture = GeneratorFixture([
                "App/Child.swift": "@Mockable protocol Child where Self: \(inherited) {}",
                "App/Base.swift": "class \(declared) {}"
            ])

            #expect(try fixture.failure()?.message == "superclass constraint 'Base' of protocol 'Child' is not supported")
        }
    }

    @Test func `an NSObject constraint is diagnosed`() throws {
        let fixture = GeneratorFixture(["App/Child.swift": "@Mockable protocol Child where Self: NSObject {}"])

        #expect(try fixture.failure()?.message == "superclass constraint 'NSObject' of protocol 'Child' is not supported")
    }

    @Test(arguments: [
        ("protocol Child where Item.Element == Self { associatedtype Item: Sequence }", 32),
        ("protocol Child { associatedtype Item: Sequence where Item.Element == Self }", 64),
        ("protocol Child: Parent where Item.Element == Self {}", 1)
    ])
    func `other requirements that mention Self are diagnosed`(declaration: String, column: Int) throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "@Mockable \(declaration)\nprotocol Parent { associatedtype Item: Sequence }"
        ])

        #expect(try fixture.failure() == .init(
            location: "App/Child.swift:1:\(column)",
            message: "'Item.Element == Self' is not supported: the mock cannot refer to itself in a generic requirement"
        ))
    }

    @Test func `an associated type constrained by Self is diagnosed`() throws {
        let fixture = GeneratorFixture(["App/Tree.swift": "@Mockable protocol Tree { associatedtype Children: Collection<Self> }"])
        #expect(try fixture.failure() == .init(
            location: "App/Tree.swift:1:52",
            message: "'Children: Collection<Self>' is not supported: the mock cannot refer to itself in a generic requirement"
        ))

        // A path that starts from Self is an associated type.
        fixture.sources["App/Tree.swift"] = "@Mockable protocol Tree { associatedtype Leaf; associatedtype Children: Collection<Self.Leaf> }"
        #expect(try fixture.generate().contains("class TreeMock<_Mock_Leaf, _Mock_Children: Collection<_Mock_Leaf>>: Tree"))
    }
}
