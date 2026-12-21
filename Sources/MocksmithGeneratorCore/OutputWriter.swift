import Foundation
import MocksmithGeneration

/// The name of the file generated for a target source: its stem for
/// readability and a hash of its path to keep names unique within the target.
/// `Plugins/MocksmithBuildPlugin/plugin.swift` declares the same names.
func generatedFileName(for path: String) -> String {
    let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    return "\(stem).\(stableIdentifier(path)).generated.swift"
}

/// Writes one file per target source, so editing a source rewrites only its
/// own output, and removes generated files of sources that left the target.
func writeGeneratedFiles(_ files: [String: GeneratedFile], for targetPaths: [String], to directory: URL) throws {
    var names = Set<String>()
    for path in targetPaths {
        let name = generatedFileName(for: path)
        names.insert(name)
        try write(Data((files[path]?.source ?? emptyGeneratedFile).utf8), to: directory.appendingPathComponent(name))
    }
    let existing = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    for name in existing where name.hasSuffix(".generated.swift") && !names.contains(name) {
        do {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        } catch {
            throw GeneratorError.source(
                .init(path: directory.appendingPathComponent(name).path, line: 1, column: 1),
                "cannot remove stale generated output: \(error.localizedDescription)"
            )
        }
    }
}

func write(_ data: Data, to output: URL) throws {
    do {
        if (try? Data(contentsOf: output)) == data {
            return
        }
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: output, options: .atomic)
    } catch {
        throw GeneratorError.source(
            .init(path: output.path, line: 1, column: 1),
            "cannot write generated output: \(error.localizedDescription)"
        )
    }
}
