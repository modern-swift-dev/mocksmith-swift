import Foundation
@testable import MocksmithGeneratorCore
import Testing

struct ExecutableIdentityTests {
    @Test func `identifies the running executable`() throws {
        let identity = try #require(ExecutableIdentity.current())
        #expect(FileManager.default.fileExists(atPath: identity.path))
        #expect(identity.size > 0)
        #expect(ExecutableIdentity.current() == identity)
    }

    /// The generator's cache stores this shape.
    @Test func `round trips through JSON`() throws {
        let identity = try #require(ExecutableIdentity.current())
        let decoded = try JSONDecoder().decode(ExecutableIdentity.self, from: JSONEncoder().encode(identity))
        #expect(decoded == identity)
    }
}
