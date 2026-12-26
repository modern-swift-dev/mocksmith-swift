import Foundation
@testable import MocksmithGeneratorCore
import Testing

/// NIST FIPS 180-2 known answers. The build plugin compiles the same file
/// through a symbolic link, so these cover its digests too.
struct SHA256Tests {
    static let vectors: [(input: String, digest: String)] = [
        ("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
        ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
        (
            "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        ),
        // 112 bytes: the padding spills into a third block.
        (
            "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu",
            "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1"
        ),
        (String(repeating: "a", count: 1_000_000), "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    ]

    @Test(arguments: vectors.indices) func `known answer`(index: Int) {
        let (input, digest) = Self.vectors[index]
        #expect(SHA256.hexDigest(of: Data(input.utf8)) == digest)
        #expect(SHA256.portableHexDigest(of: Data(input.utf8)) == digest)
    }
}
