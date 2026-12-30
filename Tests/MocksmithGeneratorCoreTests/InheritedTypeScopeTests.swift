import Testing

struct InheritedTypeScopeTests {
    @Test func `a target type does not replace the type a parent uses`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\n@Mockable protocol Child: P { func own(_ event: Event) }",
            "App/Event.swift": "struct Event {}",
            "Core/P.swift": "public protocol P { func handle(_ events: [Event], kind: Event.Kind) throws(Event) -> Event? }",
            "Core/Event.swift": "public struct Event {}"
        ])

        let generated = try fixture.generate()
        #expect(generated.contains(
            "func handle(_ events: [Core.Event], kind: Core.Event.Kind) throws(Core.Event) -> Core.Event?"
        ))
        #expect(generated.contains("func own(_ event: Event)"))

        // Names are qualified only while they would mean something else.
        fixture.sources["App/Event.swift"] = "private struct Event {}"
        #expect(try fixture.generate().contains("func handle(_ events: [Event], kind: Event.Kind) throws(Event) -> Event?"))
    }

    @Test func `an import of the parent does not make a type of the child ambiguous`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": """
            import Core
            import Own
            @Mockable protocol Child: P { func own(_ event: Event) }
            @Mockable protocol Direct { func direct(_ event: Event) }
            """,
            "Core/P.swift": "import Types\npublic protocol P { func handle(_ event: Event) }",
            "Own/Event.swift": "public struct Event {}",
            "Types/Event.swift": "public struct Event {}"
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("func own(_ event: Own.Event)"))
        #expect(generated.contains("func handle(_ event: Types.Event)"))
        #expect(generated.contains("func direct(_ event: Own.Event)"))
        fixture.sources["Own/Event.swift"] = "struct Event {}"
        #expect(try fixture.generate().contains("func handle(_ event: Event)"))
    }

    @Test func `an import without readable source does not make a type ambiguous`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": """
            import Core
            import Own
            struct Local {}
            @Mockable protocol Child: P { func own(_ event: Event, _ local: Local) }
            """,
            "Core/P.swift": "import Foundation\npublic struct Token {}\npublic protocol P { func handle(_ token: Token, at date: Date) }",
            "Own/Event.swift": "public struct Event {}"
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("    func own(_ event: Own.Event, _ local: Local)"))
        #expect(generated.contains("    func handle(_ token: Core.Token, at date: Date)"))

        // The name stays as it is where the module cannot be written.
        fixture.sources["Own/Event.swift"] = "public enum Own {}\npublic struct Event {}"
        #expect(try fixture.generate().contains("    func own(_ event: Event, _ local: Local)"))
    }

    @Test func `an alias in an extension of the parent belongs to the parent`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\nstruct Row {}\n@Mockable protocol Child: P { func own(_ row: Int) }",
            "Core/P.swift": "public protocol P { func handle(_ row: Row); func own(_ row: Self.Row) }",
            "Core/Row.swift": "extension Core.P { public typealias Row = Int }\npublic struct Other {}\nextension Other { public typealias Row = String }"
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("    func handle(_ row: ChildMock.Row)"))
        #expect(generated.components(separatedBy: "    func own(").count == 2)

        // The cache notices an extension that changes.
        fixture.sources["Core/Row.swift"] = "public struct Row {}"
        #expect(try fixture.generate().contains("    func handle(_ row: Core.Row)"))
    }

    @Test(arguments: [("Core.Event", ""), ("Foundation.Date", "import Foundation\n")])
    func `a module name that is also a type is diagnosed`(type: String, imports: String) throws {
        let module = String(type.prefix { $0 != "." })
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\nenum \(module) {}\n@Mockable protocol Child: P {}",
            "Core/P.swift": "\(imports)public struct Event {}\npublic protocol P { func handle(_ value: \(type)) }"
        ])

        #expect(try fixture.failure() == .init(
            location: "App/Child.swift:3:1",
            message: """
            cannot mock 'Child': type '\(type)' of inherited protocol 'P' cannot be written in the mock \
            because 'App.\(module)' has the same name as its module; write it without its module name in 'P', or rename 'App.\(module)'
            """
        ))
    }

    @Test func `types with backticks are the types they name`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": """
            import Core
            struct `Event` {}
            protocol Local { func tag(_ tag: `Core`.`Tag`) -> Int }
            @Mockable protocol Child: P, Local { func own(_ event: `Event`) }
            """,
            "Core/P.swift": """
            public struct Event {}
            public struct `Tag` {}
            public protocol P { func handle(_ event: `Event`); func tag(_ tag: Tag) -> Int; func generic<`Event`>(_ event: Event) }
            """
        ])

        let generated = try fixture.generate()
        #expect(generated.contains("    func handle(_ event: Core.`Event`)"))
        #expect(generated.contains("    func own(_ event: `Event`)"))
        #expect(generated.contains("    func generic<`Event`>(_ event: Event)"))
        #expect(generated.components(separatedBy: "    func tag(").count == 2)
    }

    @Test func `an error is reported at the requirement when type names are rewritten`() throws {
        let fixture = GeneratorFixture(["App/Service.swift": """
        struct Key {}
        @Mockable protocol Service {
            typealias Key = String
            func load(_ key: Key)
            associatedtype Item: ~Copyable
        }
        """])

        #expect(try fixture.failure() == .init(location: "App/Service.swift:5:5", message: "noncopyable associated types are not supported yet"))
        fixture.sources["App/Service.swift"] = "struct Key {}\n@Mockable protocol Service { typealias Key = String; func load(_ key: Key) }"
        #expect(try fixture.generate().contains("func load(_ key: ServiceMock.Key)"))
    }

    @Test func `requirements are the same only if their types are`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": """
            import Core
            struct Event {}
            protocol Local { func handle(_ event: Event) -> Int; func tag(_ tag: Core.Tag) -> Int }
            @Mockable protocol Child: P, Local {}
            """,
            "Core/P.swift": """
            public struct Event {}
            public struct Tag {}
            public protocol P { func handle(_ event: Event) -> Int; func tag(_ tag: Tag) throws -> Int }
            """
        ])

        let generated = try fixture.generate()
        #expect(generated.components(separatedBy: "    func handle(").count == 3)
        #expect(generated.components(separatedBy: "    func tag(").count == 2)
        #expect(generated.contains("    func tag(_ tag: Core.Tag) -> Int"))
    }

    @Test func `an associated type is visible only to protocols that inherit it`() throws {
        let fixture = GeneratorFixture(["App/Child.swift": """
        struct Value {}
        protocol Provider { associatedtype Value; func provide() -> Value }
        protocol Refining: Provider { func refine(_ value: Value) }
        protocol User { func use(_ value: Value); func generic<Value>(_ value: Value) }
        @Mockable protocol Child: Refining, User {}
        """])

        let generated = try fixture.generate()
        #expect(generated.contains("func provide() -> _Mock_Value"))
        #expect(generated.contains("func refine(_ value: _Mock_Value)"))
        #expect(generated.contains("func use(_ value: App.Value)"))
    }

    @Test func `a type of Swift is qualified when every import is readable`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\nstruct Result {}\n@Mockable protocol Child: P {}",
            "Core/P.swift": "public protocol P { func load() -> Result<Int, any Error> }"
        ])

        #expect(try fixture.generate().contains("func load() -> Swift.Result<Int, any Error>"))
    }

    @Test func `a type whose origin cannot be read is diagnosed`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\nstruct Date {}\n@Mockable protocol Child: P {}",
            "Core/P.swift": "import Foundation\npublic protocol P { func load() -> Date }"
        ])

        #expect(try fixture.failure() == .init(
            location: "App/Child.swift:3:1",
            message: """
            cannot mock 'Child': type 'Date' of inherited protocol 'P' comes from a module without readable source \
            and has the same name as 'App.Date'; write it with its module name in 'P', or rename 'App.Date'
            """
        ))
        fixture.sources["Core/P.swift"] = "import Foundation\npublic protocol P { func load() -> Foundation.Date }"
        #expect(try fixture.generate().contains("func load() -> Foundation.Date"))
    }

    @Test func `a type hidden behind a type named like its module is diagnosed`() throws {
        let fixture = GeneratorFixture([
            "App/Child.swift": "import Core\nstruct Event {}\n@Mockable protocol Child: P {}",
            "Core/P.swift": "public enum Core {}\npublic struct Event {}\npublic protocol P { func handle(_ event: Event) }"
        ])

        #expect(try fixture.failure() == .init(
            location: "App/Child.swift:3:1",
            message: """
            cannot mock 'Child': type 'Event' of inherited protocol 'P' has the same name as 'App.Event', \
            and cannot be written as 'Core.Event' because a type is also named 'Core'
            """
        ))
    }
}
