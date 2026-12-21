import Foundation
@testable import MocksmithGeneratorCore
import Testing

struct ExecutableIdentityTests {
    @Test func identifiesTheRunningExecutable() throws {
        let identity = try #require(ExecutableIdentity.current())
        #expect(FileManager.default.fileExists(atPath: identity.path))
        #expect(identity.size > 0)
        #expect(ExecutableIdentity.current() == identity)
    }

    /// The plugin's import cache and the generator's cache both store this shape.
    @Test func roundTripsThroughJSON() throws {
        let identity = try #require(ExecutableIdentity.current())
        let decoded = try JSONDecoder().decode(ExecutableIdentity.self, from: JSONEncoder().encode(identity))
        #expect(decoded == identity)
    }
}
