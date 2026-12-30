import Testing

/// Each unsupported protocol gives one error that says why, at the protocol.
struct UnsupportedProtocolTests {
    private typealias Failure = GeneratorFixture.Failure

    private func failure(_ source: String, parent: String = "") throws -> Failure? {
        try GeneratorFixture(["App/Child.swift": source, "Core/Parent.swift": parent]).failure()
    }

    // MARK: - Parents that cannot be resolved

    @Test func `an unresolved parent is reported at its name`() throws {
        let failure = try failure("""
        import Foundation

        struct Other {}

        @Mockable
        protocol Child: Sendable,
            Missing {}
        """)
        #expect(failure?.location == "App/Child.swift:7:5")
        #expect(failure?.message.hasPrefix("cannot resolve inherited protocol or composition alias 'Missing' of 'Child'") == true)
    }

    @Test func `an unresolved parent of a parent is reported at the parent`() throws {
        let failure = try failure("import Core\n@Mockable protocol Child: Parent {}", parent: "\npublic protocol Parent where Self: Missing {}")
        #expect(failure?.location == "Core/Parent.swift:2:36")
        #expect(failure?.message.hasPrefix("cannot resolve inherited protocol or composition alias 'Missing' of 'Parent'") == true)
    }

    @Test func `a parent without readable source is reported at its name`() throws {
        #expect(try failure("import SDK\n@Mockable protocol Child: SDK.Parent {}") == Failure(
            location: "App/Child.swift:2:27",
            message: "inherited protocol 'SDK.Parent' of 'Child' has no readable source available; "
                + "binary, SDK, and precompiled modules are unsupported; "
                + "in an Xcode project, so are package products and targets with a custom module name"
        ))
    }

    @Test func `an inherited type that is not a protocol is reported at its name`() throws {
        #expect(try failure("struct Value {}\n@Mockable protocol Child: Value {}") == Failure(
            location: "App/Child.swift:2:27", message: "inherited type 'App.Value' of 'Child' is not a protocol"
        ))
        #expect(try failure("class Base {}\n@Mockable protocol Child: Base {}")?.location == "App/Child.swift:2:27")
    }

    @Test func `a constrained parent is reported with the supported spelling`() throws {
        #expect(try failure("protocol Parent<Item> { associatedtype Item }\n@Mockable protocol Child: Parent<Int> {}") == Failure(
            location: "App/Child.swift:2:27",
            message: "constrained parent 'Parent<Int>' of 'Child' is not supported; "
                + "inherit 'Parent' and fix its associated types in a 'where' clause"
        ))
    }

    @Test(arguments: ["Namespace.Parent", "App.Namespace.Parent"])
    func `a parent nested in a type is reported as nested`(parent: String) throws {
        #expect(try failure("enum Namespace { protocol Parent {} }\n@Mockable protocol Child: \(parent) {}") == Failure(
            location: "App/Child.swift:2:27",
            message: "inherited protocol '\(parent)' of 'Child' is nested in a type; only top-level protocols can be inherited"
        ))
    }

    // MARK: - Parents that cannot be read

    @Test func `conditional requirements of a parent are reported with the parent`() throws {
        #expect(try failure("import Core\n@Mockable protocol Child: Parent {}", parent: """
        public protocol Parent {
            func always()
            #if DEBUG
                func debug()
            #endif
        }
        """) == Failure(
            location: "App/Child.swift:2:1",
            message: "cannot mock 'Child': inherited protocol 'Parent' has requirements inside #if, "
                + "which are not supported (Parent.swift:3)"
        ))
    }

    @Test func `a syntax error in a parent is reported with the parent`() throws {
        #expect(try failure("import Core\n@Mockable protocol Child: Parent {}", parent: """
        public protocol Parent {
            func first()
            func second(
        }
        """)?.message.hasPrefix("cannot mock 'Child': inherited protocol 'Parent' has a syntax error (Parent.swift:") == true)
        #expect(try failure("import Core\n@Mockable protocol Child: Parent {}", parent: "public protocol Parent { func () }") == Failure(
            location: "App/Child.swift:2:1",
            message: "cannot mock 'Child': inherited protocol 'Parent' has a syntax error (Parent.swift:1)"
        ))
    }

    @Test func `an unsupported requirement of a parent is reported with the parent`() throws {
        #expect(try failure("import Core\n@Mockable protocol Child: Parent {}", parent: """
        public protocol Parent { associatedtype Item: ~Copyable }
        """) == Failure(
            location: "App/Child.swift:2:1",
            message: "noncopyable associated types are not supported yet; 'Child' inherits this from 'Parent'"
        ))
    }

    // MARK: - Unsupported kinds of protocols

    @Test(arguments: ["DistributedActor", "Distributed.DistributedActor"])
    func `distributed actors are reported as unsupported`(parent: String) throws {
        #expect(try failure("import Distributed\n@Mockable protocol Child: \(parent) {}") == Failure(
            location: "App/Child.swift:2:27",
            message: "protocol 'Child' inherits 'DistributedActor', but distributed actors are not supported"
        ))
    }

    @Test(arguments: ["~Escapable", "~Swift.Escapable"])
    func `non-escapable protocols are reported as unsupported`(parent: String) throws {
        #expect(try failure("@Mockable protocol Child: ~Copyable, \(parent) {}") == Failure(
            location: "App/Child.swift:1:38",
            message: "protocol 'Child' inherits '~Escapable', but non-escapable types are not supported"
        ))
    }

    @Test(arguments: [
        "func f<T: ~Escapable>(_ value: borrowing T)",
        "func f<T>(_ value: borrowing T) where T: ~Copyable, T: ~Escapable",
        "func f(_ value: borrowing some ~Copyable & ~Escapable)",
        "subscript<T: ~Escapable>(value: T) -> Int { get }",
        "init<T: ~Escapable>(_ value: borrowing T)",
        "associatedtype Item: ~Copyable, ~Escapable"
    ])
    func `non-escapable parameters are reported as unsupported`(requirement: String) throws {
        #expect(try failure("@Mockable protocol Service { \(requirement) }") == Failure(
            location: "App/Child.swift:1:30", message: "non-escapable types are not supported"
        ))
    }

    @Test func `a duplicated associated type is reported`() throws {
        let source = "protocol Service { associatedtype Item; associatedtype Item }"
        #expect(try failure("@Mockable \(source)") == Failure(
            location: "App/Child.swift:1:51", message: "associated type 'Item' is declared more than once"
        ))
        #expect(try failure("@Mockable protocol Child: Service {}\n\(source)") == Failure(
            location: "App/Child.swift:1:1",
            message: "associated type 'Item' is declared more than once; 'Child' inherits this from 'Service'"
        ))
    }

    @Test func `errors show source types as written and other names without backticks`() throws {
        #expect(try failure("@Mockable protocol Service { associatedtype `Item`; associatedtype Item }")?.message
            == "associated type 'Item' is declared more than once")
        #expect(try failure("enum Namespace { protocol Parent {} }\n@Mockable protocol Child: `Namespace`.Parent {}")?.message
            == "inherited protocol '`Namespace`.Parent' of 'Child' is nested in a type; only top-level protocols can be inherited")
        #expect(try failure("protocol `Raw Parent`<Item> { associatedtype Item }\n@Mockable protocol `Raw Child`: `Raw Parent`<Int> {}")?.message
            == "constrained parent '`Raw Parent`<Int>' of 'Raw Child' is not supported; "
            + "inherit '`Raw Parent`' and fix its associated types in a 'where' clause")
        #expect(try failure("import Core\n@Mockable protocol Child: `Raw Parent` {}", parent: "public protocol `Raw Parent` { func () }")?.message
            == "cannot mock 'Child': inherited protocol 'Raw Parent' has a syntax error (Parent.swift:1)")
    }

    @Test func `an inheriting macro protocol inside a condition is reported`() throws {
        let source = "protocol Parent {}\n#if DEBUG\n@Mockable(.macro) protocol Child: Parent {}\n#endif"
        #expect(try failure(source) == Failure(
            location: "App/Child.swift:3:1",
            message: "protocols with custom inheritance are generated by the build plugin, which requires an unconditional top-level protocol"
        ))
        #expect(try failure("#if DEBUG\n@Mockable(.macro) protocol Child: Sendable, Escapable {}\n#endif") == nil)
    }

    @Test func `a parenthesized mode selects the macro`() throws {
        #expect(try !GeneratorFixture(["App/Service.swift": "@Mockable((.macro)) protocol Service {}"]).generate().contains("ServiceMock"))
        #expect(try GeneratorFixture(["App/Service.swift": "@Mockable((.buildPlugin)) protocol Service {}"]).generate().contains("ServiceMock"))
    }

    // MARK: - Types that the mock hides

    private static let hiddenTypeMessage = "the mock declares a type named 'Calls', which hides the one that this requirement uses; "
        + "write it with its module or enclosing type, or use a type alias"

    @Test func `an associated type fixed to a hidden type is reported at the requirement`() throws {
        #expect(try failure("struct Calls {}\n@Mockable protocol Child where Item == Calls { associatedtype Item }") == Failure(
            location: "App/Child.swift:2:32", message: Self.hiddenTypeMessage
        ))
    }

    @Test func `an inherited requirement that uses a hidden type is reported with its protocol`() throws {
        let parent = "public struct Calls {}\npublic protocol Parent { func load(_ calls: Calls) }"
        #expect(try failure("import Core\n@Mockable protocol Child: Parent {}", parent: parent) == Failure(
            location: "App/Child.swift:2:1", message: Self.hiddenTypeMessage + "; 'Child' inherits this from 'Parent'"
        ))
    }
}
