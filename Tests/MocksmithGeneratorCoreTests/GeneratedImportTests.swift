import Testing

/// How generated files import modules. Builds of real packages and of the target
/// with internal imports prove that the compiler accepts each form.
struct GeneratedImportTests {
    @Test func `imports follow the access that the target gives a module anywhere`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\n@Mockable protocol Child: P {}",
            "Core/P.swift": "public import Foundation\npublic protocol P { func date() -> Date }"
        ])
        #expect(try fixture.generate().contains("\nimport Core\nimport Foundation\nimport Mocksmith\n"))

        // A plain import would now be ambiguous, though this file has no protocols or types.
        fixture.sources["App/Now.swift"] = "internal import Foundation\nfunc now() -> Date { Date() }"
        #expect(try fixture.generate().contains("\nimport Core\nimport Mocksmith\ninternal import Foundation\n"))
        fixture.sources["App/Now.swift"] = "import Foundation\nfunc now() -> Date { Date() }"
        #expect(try fixture.generate().contains("\nimport Core\nimport Foundation\nimport Mocksmith\n"))
    }

    @Test func `a public import is kept while a type could come from it`() throws {
        let fixture = GeneratorFixture([
            "App/Service.swift": "public import Foundation\n@Mockable public protocol Service { func load(_ user: User) -> Int }",
            "App/User.swift": "public struct User {}"
        ])
        #expect(try !fixture.generate().contains("public import Foundation"))

        fixture.sources["App/User.swift"] = "public struct Person {}"
        #expect(try fixture.generate().contains("""
        #if hasFeature(InternalImportsByDefault)
        public import Foundation
        #else
        import Foundation
        #endif
        """))
    }

    @Test func `module names are written in backticks where they need them`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import `default`\nimport `Core`\n@Mockable protocol Child: P, Q {}",
            "Core/P.swift": "public protocol P { func p() }",
            "default/Q.swift": "public protocol Q { func q() }"
        ])

        #expect(try fixture.generate().contains("\nimport Core\nimport Mocksmith\nimport `default`\n"))
    }
}
