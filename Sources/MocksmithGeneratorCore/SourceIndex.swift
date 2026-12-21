import Foundation

struct SourceInput {
    let module: String
    let path: String
    let source: String
    /// Computed from the bytes read from disk, so each file is read only once.
    let digest: String

    var fingerprint: SourceFingerprint {
        SourceFingerprint(module: module, path: path, digest: digest)
    }
}

/// What the cache records about a source file: its content digest rather than
/// its text, so the cache stays small while still detecting any edit.
struct SourceFingerprint: Codable, Equatable {
    let module: String
    let path: String
    let digest: String
}

struct SourceSnapshot: Codable, Equatable {
    let modules: [String]
    let sources: [SourceFingerprint]
    /// The texts behind `sources`, kept in memory for parsing but never cached.
    let contents: [SourceInput]

    private enum CodingKeys: String, CodingKey {
        case modules
        case sources
    }

    init(targetOf arguments: Arguments) throws {
        self.init(
            modules: Set(arguments.modules.map(\.name)).sorted(),
            contents: try Self.read(arguments.modules.filter { $0.name == arguments.targetModule })
        )
    }

    init(modules: [String], contents: [SourceInput]) {
        self.modules = modules
        self.contents = contents
        sources = contents.map(\.fingerprint)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        modules = try container.decode([String].self, forKey: .modules)
        sources = try container.decode([SourceFingerprint].self, forKey: .sources)
        contents = []
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.modules == rhs.modules && lhs.sources == rhs.sources
    }

    func includingDependencies(from arguments: Arguments) throws -> Self {
        let dependencies = try Self.read(arguments.modules.filter { $0.name != arguments.targetModule })
        return Self(modules: modules, contents: (contents + dependencies).sorted {
            ($0.module, $0.path) < ($1.module, $1.path)
        })
    }

    private static func read(_ modules: [ModuleInput]) throws -> [SourceInput] {
        var sources: [SourceInput] = []
        for module in modules.sorted(by: { $0.name < $1.name }) {
            for path in module.paths.sorted() {
                let data: Data
                do {
                    data = try Data(contentsOf: URL(fileURLWithPath: path))
                } catch {
                    throw GeneratorError.source(
                        .init(path: path, line: 1, column: 1),
                        "cannot read source: \(error.localizedDescription)"
                    )
                }
                // Read every input in the relevant modules: a previously irrelevant
                // file may gain a declaration, even with unchanged size and mtime.
                let isRelevant = data.withUnsafeBytes { bytes in
                    ["Mockable", "protocol", "typealias", "@_exported"].contains { containsText($0, in: bytes) }
                }
                guard isRelevant else {
                    continue
                }
                guard let source = String(data: data, encoding: .utf8) else {
                    throw GeneratorError.source(
                        .init(path: path, line: 1, column: 1),
                        "cannot read source: the file is not valid UTF-8"
                    )
                }
                sources.append(SourceInput(module: module.name, path: path, source: source, digest: SHA256.hexDigest(of: data)))
            }
        }
        return sources
    }
}

/// Names that follow a `protocol` or `typealias` keyword anywhere in `source`,
/// a superset of its top-level protocol and alias declarations found without
/// parsing. Returns nil when a comment follows a keyword, since the declared
/// name cannot then be read lexically.
func declaredNames(in source: String) -> Set<String>? {
    var source = source
    return source.withUTF8 { bytes -> Set<String>? in
        var names = Set<String>()
        for keyword in ["protocol", "typealias"] {
            let keyword = Array(keyword.utf8)
            var index = 0
            while let start = firstIndex(of: keyword, in: bytes, from: index) {
                index = start + keyword.count
                if start > 0, isIdentifierByte(bytes[start - 1]) {
                    continue
                }
                var position = index
                while position < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[position]) {
                    position += 1
                }
                guard position < bytes.count else {
                    continue
                }
                if bytes[position] == UInt8(ascii: "/") {
                    return nil
                }
                // Other text right after the keyword makes it part of a longer token.
                guard position > index else {
                    continue
                }
                let isEscaped = bytes[position] == UInt8(ascii: "`")
                let nameStart = isEscaped ? position + 1 : position
                var nameEnd = nameStart
                while nameEnd < bytes.count, isIdentifierByte(bytes[nameEnd]) {
                    nameEnd += 1
                }
                guard nameEnd > nameStart else {
                    continue
                }
                // Identifier runs start and end next to ASCII bytes, so they always decode.
                guard let name = String(bytes: UnsafeBufferPointer(rebasing: bytes[nameStart ..< nameEnd]), encoding: .utf8) else {
                    return nil
                }
                names.insert(name)
                if isEscaped {
                    names.insert("`\(name)`")
                }
            }
        }
        return names
    }
}

/// Byte-wise substring search; `String.contains` compares `Character`s, which
/// costs far more on whole source files.
func containsText(_ needle: String, in source: String) -> Bool {
    var source = source
    return source.withUTF8 { containsText(needle, in: UnsafeRawBufferPointer($0)) }
}

func containsText(_ needle: String, in bytes: UnsafeRawBufferPointer) -> Bool {
    var needle = needle
    return needle.withUTF8 { needle in
        guard let base = bytes.baseAddress, let needleBase = needle.baseAddress else {
            return needle.isEmpty
        }
        return memmem(base, bytes.count, needleBase, needle.count) != nil
    }
}

func isIdentifierByte(_ byte: UInt8) -> Bool {
    byte >= 0x80 || byte == UInt8(ascii: "_")
        || (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte)
        || (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte)
        || (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
}

func firstIndex(of needle: [UInt8], in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int? {
    guard start < bytes.count, let base = bytes.baseAddress else {
        return nil
    }
    let found = needle.withUnsafeBufferPointer { needle -> UnsafeMutableRawPointer? in
        guard let needleBase = needle.baseAddress else {
            return nil
        }
        return memmem(base + start, bytes.count - start, needleBase, needle.count)
    }
    return found.map { UnsafeRawPointer(base).distance(to: UnsafeRawPointer($0)) }
}
