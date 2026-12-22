import Foundation

private enum SourceRegion {
    case code
    /// Code inside a string interpolation, with its unclosed parentheses.
    case interpolation(depth: Int)
    case lineComment
    case blockComment(depth: Int)
    case string(hashes: Int, multiline: Bool)
}

/// Keep this cache private to plugin planning; it is not a generated target resource.
private struct ImportCache: Codable, Equatable {
    struct Entry: Codable, Equatable {
        /// SHA-256 of the file's bytes; compared instead of the text itself.
        let digest: String
        /// Observed before reading; `nil` when too recent to rule out a later edit in the same timestamp tick.
        let metadata: FileMetadata?
        let modules: Set<String>
    }

    /// Any write changes the change time, and `utime` cannot restore it, so edits
    /// that preserve size and modification time still invalidate.
    struct FileMetadata: Codable, Equatable {
        let size: Int64
        let inode: UInt64
        let modificationTime: Int64
        let changeTime: Int64

        init?(path: URL) {
            var info = stat()
            guard stat(path.path, &info) == 0 else {
                return nil
            }
            #if canImport(Darwin)
                let (modification, change) = (info.st_mtimespec, info.st_ctimespec)
            #else
                let (modification, change) = (info.st_mtim, info.st_ctim)
            #endif
            size = Int64(info.st_size)
            inode = UInt64(info.st_ino)
            modificationTime = Int64(modification.tv_sec) * 1_000_000_000 + Int64(modification.tv_nsec)
            changeTime = Int64(change.tv_sec) * 1_000_000_000 + Int64(change.tv_nsec)
        }
    }

    let version: Int
    let executable: ExecutableIdentity
    let files: [String: Entry]
}

struct ImportScanner {
    /// Do not backtrack across whole runs of masked, otherwise blank comment lines.
    /// Statements start a line or follow a semicolon, as in `import A; import B`.
    private static let importExpression: NSRegularExpression = {
        do {
            return try NSRegularExpression(
                pattern: #"(?m)(?:^|;)[^\S\r\n]*(?:(?:@[A-Za-z_][A-Za-z0-9_]*)(?:\([^)\r\n]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private|open)\s+)?import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?([A-Za-z_][A-Za-z0-9_]*)"#
            )
        } catch {
            preconditionFailure("invalid import pattern: \(error)")
        }
    }()

    private let cacheURL: URL
    private let executable: ExecutableIdentity?
    private let previous: ImportCache?
    private var files: [String: ImportCache.Entry] = [:]
    /// Files changed after this instant may still be edited within their current
    /// timestamp tick (up to 1 s on HFS+), so their metadata is not trusted.
    private let trustedChangeTime: Int64

    init(cacheURL: URL) {
        self.cacheURL = cacheURL
        trustedChangeTime = Int64((Date().timeIntervalSince1970 - 1) * 1_000_000_000)
        executable = ExecutableIdentity.current()
        if let data = try? Data(contentsOf: cacheURL),
           let cache = try? JSONDecoder().decode(ImportCache.self, from: data),
           cache.version == 3, cache.executable == executable {
            previous = cache
        } else {
            previous = nil
        }
    }

    mutating func importedModuleNames(in paths: [URL]) throws -> Set<String> {
        let expression = Self.importExpression
        var modules = Set<String>()
        for path in paths {
            let cached = previous?.files[path.path]
            let metadata = ImportCache.FileMetadata(path: path)
            let entry: ImportCache.Entry
            if let cached, let metadata, cached.metadata == metadata {
                entry = cached
            } else {
                let data = try Data(contentsOf: path)
                let digest = SHA256.hexDigest(of: data)
                let trustedMetadata = metadata.flatMap { $0.changeTime < trustedChangeTime ? $0 : nil }
                // A touched file with unchanged contents keeps its imports without rescanning.
                if let cached, cached.digest == digest {
                    entry = ImportCache.Entry(digest: digest, metadata: trustedMetadata, modules: cached.modules)
                } else {
                    let sourceCode = try sourceCodeOnly(Self.utf8Source(data, at: path))
                    let range = NSRange(sourceCode.startIndex..., in: sourceCode)
                    let imports = expression.matches(in: sourceCode, range: range).compactMap { match -> String? in
                        guard let moduleRange = Range(match.range(at: 1), in: sourceCode) else {
                            return nil
                        }
                        return String(sourceCode[moduleRange])
                    }
                    entry = ImportCache.Entry(digest: digest, metadata: trustedMetadata, modules: Set(imports))
                }
            }
            files[path.path] = entry
            modules.formUnion(entry.modules)
        }
        return modules
    }

    func save() throws {
        guard let executable else {
            return
        }
        let cache = ImportCache(version: 3, executable: executable, files: files)
        guard cache != previous else {
            return
        }
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
    }

    private static func utf8Source(_ data: Data, at path: URL) throws -> String {
        guard let source = String(bytes: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding, userInfo: [NSFilePathErrorKey: path.path])
        }
        return source
    }

    /// Masks comments and string contents, including interpolations, so only
    /// top-level code can match an import. Regions nest: interpolations may
    /// contain strings and comments. A single-line string ends at its line, so
    /// a quote this scanner misreads, as in the regex literal `/"/`, cannot
    /// hide later lines.
    private func sourceCodeOnly(_ source: String) -> String {
        let bytes = Array(source.utf8)
        var result = bytes
        var regions = [SourceRegion.code]
        var index = 0

        func matches(_ pattern: [UInt8], at index: Int) -> Bool {
            index + pattern.count <= bytes.count
                && bytes[index ..< index + pattern.count].elementsEqual(pattern)
        }

        func mask(_ range: Range<Int>) {
            for offset in range where result[offset] != 10 && result[offset] != 13 {
                result[offset] = 32
            }
        }

        /// Code inside an interpolation is part of a string, not a statement.
        func maskIfNested(_ range: Range<Int>) {
            if regions.count > 1 {
                mask(range)
            }
        }

        /// Comments, strings, and interpolation parentheses in code.
        func scanCode() {
            if matches([47, 47], at: index) {
                mask(index ..< index + 2)
                index += 2
                regions.append(.lineComment)
            } else if matches([47, 42], at: index) {
                mask(index ..< index + 2)
                index += 2
                regions.append(.blockComment(depth: 1))
            } else if bytes[index] == 35 || bytes[index] == 34 {
                var quoteIndex = index
                while quoteIndex < bytes.count, bytes[quoteIndex] == 35 {
                    quoteIndex += 1
                }
                guard quoteIndex < bytes.count, bytes[quoteIndex] == 34 else {
                    maskIfNested(index ..< index + 1)
                    index += 1
                    return
                }
                let hashes = quoteIndex - index
                let multiline = matches([34, 34, 34], at: quoteIndex)
                let openingLength = hashes + (multiline ? 3 : 1)
                mask(index ..< index + openingLength)
                index += openingLength
                regions.append(.string(hashes: hashes, multiline: multiline))
            } else if case let .interpolation(depth) = regions[regions.count - 1], bytes[index] == 40 || bytes[index] == 41 {
                mask(index ..< index + 1)
                index += 1
                if bytes[index - 1] == 40 {
                    regions[regions.count - 1] = .interpolation(depth: depth + 1)
                } else if depth > 0 {
                    regions[regions.count - 1] = .interpolation(depth: depth - 1)
                } else {
                    regions.removeLast()
                }
            } else {
                maskIfNested(index ..< index + 1)
                index += 1
            }
        }

        func scanString(hashes: Int, multiline: Bool) {
            let delimiter = [UInt8](repeating: 35, count: hashes)
            let closing = [UInt8](repeating: 34, count: multiline ? 3 : 1) + delimiter
            if matches(closing, at: index) {
                mask(index ..< index + closing.count)
                index += closing.count
                regions.removeLast()
            } else if matches([92] + delimiter, at: index) {
                // An escape: `\(` opens an interpolation; any other escaped
                // character, such as a quote, is consumed with it.
                let escaped = index + 1 + hashes
                if escaped < bytes.count, bytes[escaped] == 40 {
                    mask(index ..< escaped + 1)
                    index = escaped + 1
                    regions.append(.interpolation(depth: 0))
                } else {
                    let end = escaped < bytes.count && bytes[escaped] != 10 && bytes[escaped] != 13 ? escaped + 1 : escaped
                    mask(index ..< end)
                    index = end
                }
            } else {
                mask(index ..< index + 1)
                index += 1
            }
        }

        while index < bytes.count {
            if bytes[index] == 10 || bytes[index] == 13 {
                if let line = regions.firstIndex(where: {
                    if case .string(_, multiline: false) = $0 {
                        true
                    } else {
                        false
                    }
                }) {
                    regions.removeSubrange(line...)
                }
                if case .lineComment = regions[regions.count - 1] {
                    regions.removeLast()
                }
                index += 1
                continue
            }

            switch regions[regions.count - 1] {
                case .code where bytes[index] != 47 && bytes[index] != 35 && bytes[index] != 34:
                    index += 1

                case .code,
                     .interpolation:
                    scanCode()

                case .lineComment:
                    mask(index ..< index + 1)
                    index += 1

                case let .blockComment(depth):
                    if matches([47, 42], at: index) {
                        mask(index ..< index + 2)
                        index += 2
                        regions[regions.count - 1] = .blockComment(depth: depth + 1)
                    } else if matches([42, 47], at: index) {
                        mask(index ..< index + 2)
                        index += 2
                        if depth == 1 {
                            regions.removeLast()
                        } else {
                            regions[regions.count - 1] = .blockComment(depth: depth - 1)
                        }
                    } else {
                        mask(index ..< index + 1)
                        index += 1
                    }

                case .string where bytes[index] != 34 && bytes[index] != 92:
                    mask(index ..< index + 1)
                    index += 1

                case let .string(hashes, multiline):
                    scanString(hashes: hashes, multiline: multiline)
            }
        }

        return String(bytes: result, encoding: .utf8) ?? ""
    }
}
