import Testing

/// Parent lookup follows Swift's rules; each expectation was checked with the compiler.
struct ParentLookupTests {
    private static let core = "public protocol P { func core() }"

    @Test func `an exported import in another file is visible to the whole target`() throws {
        let fixture = GeneratorFixture([
            "App/Exports.swift": "@_exported import Core",
            "App/Child.swift": "@Mockable protocol Child: P {}",
            "Core/P.swift": Self.core
        ])

        #expect(try fixture.generate().contains("func core()"))
        fixture.sources["App/Exports.swift"] = "import Core"
        #expect(try fixture.failure()?.message.contains("cannot resolve inherited protocol or composition alias 'P'") == true)
    }

    @Test func `an exported import in another file is visible to a whole dependency`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Middle\n@Mockable protocol Child: Q {}",
            "Middle/Exports.swift": "@_exported import Core",
            "Middle/Q.swift": "public protocol Q: P { func middle() }",
            "Core/P.swift": Self.core
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("func core()"))
        #expect(generated.contains("func middle()"))
    }

    @Test func `a qualified name finds what its module exports`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Facade\n@Mockable protocol Child: Facade.P {}",
            "Facade/Exports.swift": "@_exported import Core",
            "Core/P.swift": Self.core
        ])

        #expect(try fixture.generate().contains("func core()"))
        // A module's own declaration hides the ones it re-exports.
        fixture.sources["Facade/P.swift"] = "public protocol P { func facade() }"
        #expect(try fixture.generate().contains("func facade()"))
        fixture.sources["App/Child.swift"] = "import Facade\n@Mockable protocol Child: P {}"
        #expect(try fixture.generate().contains("func facade()"))
    }

    @Test func `a declaration is found when comments surround its name`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "@Mockable protocol Child: P, Q {}",
            "App/P.swift": "// A protocol\n// or class\nprotocol /* a /* nested */ comment */ P { func commented() }",
            "App/Q.swift": "protocol // comment\n    Q { func nextLine() }"
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("func commented()"))
        #expect(generated.contains("func nextLine()"))
    }

    @Test func `internal protocols of other modules are not candidates`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\nimport Other\n@Mockable protocol Child: P {}",
            "Core/P.swift": Self.core,
            "Other/P.swift": "protocol P { func other() }"
        ])

        #expect(try fixture.generate().contains("func core()"))
        fixture.sources["Other/P.swift"] = "public protocol P { func other() }"
        #expect(try fixture.failure()?.message == "ambiguous inherited name 'P' of 'Child': Core.P, Other.P")
        fixture.sources["Core/P.swift"] = "protocol P { func core() }"
        #expect(try fixture.generate().contains("func other()"))
    }

    @Test func `package parents and internal parents of testable imports resolve`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\n@Mockable protocol Child: P {}",
            "Core/P.swift": "package protocol P { func core() }"
        ])

        #expect(try fixture.generate().contains("func core()"))
        fixture.sources["App/Child.swift"] = "@testable import Core\n@Mockable protocol Child: P {}"
        fixture.sources["Core/P.swift"] = "protocol P { func core() }"
        #expect(try fixture.generate().contains("func core()"))
        fixture.sources["App/Child.swift"] = "import Core\n@Mockable protocol Child: P {}"
        #expect(try fixture.failure() != nil)
    }

    @Test func `a private protocol of another file does not hide an imported one`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\n@Mockable protocol Child: P {}",
            "App/Other.swift": "private protocol P { func hidden() }",
            "Core/P.swift": Self.core
        ])

        #expect(try fixture.generate().contains("func core()"))
        fixture.sources["App/Other.swift"] = "protocol P { func local() }"
        #expect(try fixture.generate().contains("func local()"))
    }

    @Test func `a scoped import has priority and shows only its declaration`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import protocol Core.P\nimport Other\n@Mockable protocol Child: P {}",
            "Core/P.swift": "public protocol P { func core() }\npublic struct Event {}",
            "Other/P.swift": "public protocol P { func other() }"
        ])

        #expect(try fixture.generate().contains("func core()"))
        fixture.sources["App/Child.swift"] = "import struct Core.Event\nimport Other\n@Mockable protocol Child: P {}"
        #expect(try fixture.generate().contains("func other()"))
        fixture.sources["App/Child.swift"] = "import Core\nimport Other\n@Mockable protocol Child: P {}"
        #expect(try fixture.failure()?.message == "ambiguous inherited name 'P' of 'Child': Core.P, Other.P")
    }

    @Test(arguments: [
        ("import protocol `Core`.`P`", "P"),
        ("import protocol Core.P", "`P`"),
        ("import Core", "`Core`.P"),
        ("@testable import `Core`", "`Hidden`")
    ])
    func `an import with backticks shows the same declarations`(statement: String, parent: String) throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "\(statement)\nimport Other\n@Mockable protocol Child: \(parent) {}",
            "Core/P.swift": "public protocol `P` { func core() }\nprotocol Hidden { func core() }",
            "Other/P.swift": "public protocol P { func other() }"
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("func core()"))
        #expect(!generated.contains("func other()"))
    }

    @Test func `a declaration with backticks hides an imported one`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\n@Mockable protocol Child: P {}",
            "App/Local.swift": "protocol `P` { func local() }",
            "Core/P.swift": Self.core
        ])

        #expect(try fixture.generate().contains("func local()"))
        fixture.sources["App/Local.swift"] = "struct `P` {}"
        #expect(try fixture.failure()?.message.contains("'App.P'") == true)
    }

    @Test(arguments: ["Actor", "Sendable", "NSObjectProtocol"])
    func `a user protocol named like a marker is an ordinary parent`(name: String) throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\n@Mockable protocol Child: \(name) {}",
            "App/Parent.swift": "protocol \(name) { func act() }",
            "Core/P.swift": Self.core
        ])

        let local = try fixture.generate()
        #expect(local.contains("final class ChildMock: Child"))
        #expect(local.contains("func act()"))

        fixture.sources["App/Parent.swift"] = "struct Unrelated {}"
        #expect(try !fixture.generate().contains("func act()"))
        fixture.sources["Core/P.swift"] = "public protocol \(name) { func imported() }"
        #expect(try fixture.generate().contains("func imported()"))
        fixture.sources["App/Child.swift"] = "import Core\n@Mockable protocol Child: Core.\(name) {}"
        #expect(try fixture.generate().contains("func imported()"))
        fixture.sources["App/Child.swift"] = "import Core\n@Mockable protocol Child: Swift.\(name) {}"
        #expect(try !fixture.generate().contains("func imported()"))
    }

    @Test func `a compiler macro cannot mock a user protocol named like a marker`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "@Mockable(.macro) protocol Child: Actor {}",
            "App/Parent.swift": "protocol Actor { func act() }"
        ])

        #expect(try fixture.failure() == .init(
            location: "App/Child.swift:1:1",
            message: "@Mockable(.macro) mistakes 'App.Actor', inherited by 'Child', for Swift's 'Actor'; use @Mockable(.buildPlugin)"
        ))
        fixture.sources["App/Parent.swift"] = "protocol Unrelated {}"
        #expect(try fixture.failure() == nil)
    }
}
