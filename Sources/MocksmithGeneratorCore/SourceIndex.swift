import Foundation

struct SourceInput {
    let module: String
    let path: String
    let source: String
    /// Whether the file can matter to mocks without inherited requirements.
    let mayAffectDirectMocks: Bool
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
    /// The modules besides the target that inherited-protocol resolution read.
    /// Resolution reaches modules only through the sources of the target and of
    /// these modules, so others cannot change the result.
    let dependencies: [String]
    let sources: [SourceFingerprint]
    /// The texts behind `sources`, kept in memory for parsing but never cached.
    let contents: [SourceInput]
    /// Target sources that only declare types. Only inherited requirements can
    /// depend on them, so they are left out of `sources` until dependencies are included.
    let typeSources: [SourceInput]

    private enum CodingKeys: String, CodingKey {
        case modules
        case dependencies
        case sources
    }

    init(targetOf arguments: Arguments) throws {
        let inputs = try Self.read(arguments.modules.filter { $0.name == arguments.targetModule })
        self.init(
            modules: Set(arguments.modules.map(\.name)).sorted(),
            dependencies: [],
            contents: inputs.filter(\.mayAffectDirectMocks),
            typeSources: inputs.filter { !$0.mayAffectDirectMocks }
        )
    }

    private init(modules: [String], dependencies: [String], contents: [SourceInput], typeSources: [SourceInput]) {
        self.modules = modules
        self.dependencies = dependencies
        self.contents = contents
        self.typeSources = typeSources
        sources = contents.map(\.fingerprint)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        modules = try container.decode([String].self, forKey: .modules)
        dependencies = try container.decode([String].self, forKey: .dependencies)
        sources = try container.decode([SourceFingerprint].self, forKey: .sources)
        contents = []
        typeSources = []
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.modules == rhs.modules && lhs.dependencies == rhs.dependencies && lhs.sources == rhs.sources
    }

    /// Adds the current sources of `dependencies`, which equal a cached
    /// snapshot's only when nothing resolution read has changed.
    func including(_ dependencies: [String], from arguments: Arguments) throws -> Self {
        try including(dependencies, contents: dependencies.flatMap { dependency in
            try Self.read(arguments.modules.filter { $0.name == dependency })
        })
    }

    /// Adds sources already read from `dependencies`, and the target's types.
    func including(_ dependencies: [String], contents dependencyContents: [SourceInput]) -> Self {
        Self(modules: modules, dependencies: dependencies, contents: contents + typeSources + dependencyContents, typeSources: [])
    }

    static func read(_ modules: [ModuleInput]) throws -> [SourceInput] {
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
                let mayDeclareProtocols = data.withUnsafeBytes { bytes in
                    ["Mockable", "protocol", "typealias", "@_exported"].contains { containsText($0, in: bytes) }
                }
                // The imports of a generated file follow those of the whole target.
                let mayRestrictImports = data.withUnsafeBytes { bytes in
                    restrictedImportTexts.contains { containsText($0, in: bytes) }
                }
                let mayDeclareTypes = data.withUnsafeBytes { bytes in
                    typeKeywords.contains { containsText($0, in: bytes) }
                }
                guard mayDeclareProtocols || mayRestrictImports || mayDeclareTypes else {
                    continue
                }
                // Text that declares only types may contain anything outside their names.
                let encodings: [String.Encoding] = mayDeclareProtocols ? [.utf8] : [.utf8, .isoLatin1]
                guard let source = encodings.lazy.compactMap({ String(data: data, encoding: $0) }).first else {
                    throw GeneratorError.source(
                        .init(path: path, line: 1, column: 1),
                        "cannot read source: the file is not valid UTF-8"
                    )
                }
                sources.append(SourceInput(
                    module: module.name, path: path, source: source,
                    mayAffectDirectMocks: mayDeclareProtocols || mayRestrictImports, digest: SHA256.hexDigest(of: data)
                ))
            }
        }
        return sources
    }
}

/// How an import with less than public access starts.
let restrictedImportTexts = ["private import", "internal import", "package import"]

/// The keywords that declare types besides protocols and their aliases.
let typeKeywords = ["class", "struct", "enum", "actor"]

/// Names, without backticks, that follow a type declaration keyword anywhere in
/// `source`, a superset of its top-level protocol, alias, and type declarations
/// found without parsing. Returns nil when a name cannot be read lexically.
func declaredNames(in source: String) -> Set<String>? {
    var source = source
    return source.withUTF8 { bytes -> Set<String>? in
        var names = Set<String>()
        for keyword in ["protocol", "typealias"] + typeKeywords {
            let keyword = Array(keyword.utf8)
            var index = 0
            while let start = firstIndex(of: keyword, in: bytes, from: index) {
                index = start + keyword.count
                if start > 0, isIdentifierByte(bytes[start - 1]) {
                    continue
                }
                let position = skipTrivia(in: bytes, from: index)
                guard position < bytes.count else {
                    continue
                }
                let isEscaped = bytes[position] == UInt8(ascii: "`")
                // Other text right after the keyword makes it part of a longer token.
                guard position > index || isEscaped else {
                    continue
                }
                let nameStart = isEscaped ? position + 1 : position
                var nameEnd = nameStart
                while nameEnd < bytes.count, isEscaped ? ![0x60, 0x0A, 0x0D].contains(bytes[nameEnd]) : isIdentifierByte(bytes[nameEnd]) {
                    nameEnd += 1
                }
                guard nameEnd > nameStart else {
                    continue
                }
                // Names start and end next to ASCII bytes, so they always decode.
                guard let name = String(bytes: UnsafeBufferPointer(rebasing: bytes[nameStart ..< nameEnd]), encoding: .utf8) else {
                    return nil
                }
                names.insert(name)
            }
        }
        return names
    }
}

/// The position after any whitespace and comments that start at `start`.
private func skipTrivia(in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
    var position = start
    while position < bytes.count {
        let next = position + 1 < bytes.count ? bytes[position + 1] : 0
        switch (bytes[position], next) {
            case (0x20, _),
                 (0x09, _),
                 (0x0A, _),
                 (0x0D, _):
                position += 1
            case (UInt8(ascii: "/"), UInt8(ascii: "/")):
                while position < bytes.count, bytes[position] != 0x0A, bytes[position] != 0x0D {
                    position += 1
                }
            case (UInt8(ascii: "/"), UInt8(ascii: "*")):
                position = skipBlockComment(in: bytes, from: position)
            default:
                return position
        }
    }
    return position
}

/// The position after a block comment, which may contain other block comments.
private func skipBlockComment(in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
    var position = start
    var depth = 0
    repeat {
        let next = position + 1 < bytes.count ? bytes[position + 1] : 0
        switch (bytes[position], next) {
            case (UInt8(ascii: "/"), UInt8(ascii: "*")):
                depth += 1
                position += 2
            case (UInt8(ascii: "*"), UInt8(ascii: "/")):
                depth -= 1
                position += 2
            default:
                position += 1
        }
    } while depth > 0 && position < bytes.count
    return position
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
