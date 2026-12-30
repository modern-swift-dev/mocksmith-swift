import Foundation
import MocksmithGeneratorCore

/// Runs the generator on source texts, given as `module/file` paths, the way the
/// build plugin does. The cache is kept between runs, so edits are incremental.
final class GeneratorFixture {
    struct Failure: Error, Equatable {
        /// The failing source as `module/file:line:column`.
        let location: String
        let message: String
    }

    let target: String
    var sources: [String: String]
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    init(target: String = "App", _ sources: [String: String]) {
        self.target = target
        self.sources = sources
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Returns the text generated for every source of the target.
    func generate() throws -> String {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("Sources"))
        var modules: [String: [String]] = [:]
        for (name, source) in sources {
            let file = directory.appendingPathComponent("Sources/\(name)")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(source.utf8).write(to: file)
            modules[String(name.prefix { $0 != "/" }), default: []].append(file.path)
        }
        let output = directory.appendingPathComponent("Generated")
        var arguments = [
            "--output-directory", output.path, "--cache", directory.appendingPathComponent("cache.json").path,
            "--target-module", target
        ]
        let targetSources = (modules[target] ?? []).sorted()
        for (index, path) in targetSources.enumerated() {
            arguments += ["--output", path, "\(index).generated.swift"]
        }
        for (module, paths) in modules.sorted(by: { $0.key < $1.key }) {
            arguments += ["--module", module] + paths.sorted()
        }
        do {
            _ = try MocksmithGeneratorCore.generate(Arguments(arguments))
        } catch let GeneratorError.source(location, message) {
            let path = location.path.components(separatedBy: "/Sources/").last ?? location.path
            throw Failure(location: "\(path):\(location.line):\(location.column)", message: message)
        }
        return try targetSources.indices.map {
            try String(contentsOf: output.appendingPathComponent("\($0).generated.swift"), encoding: .utf8)
        }.joined()
    }

    /// The error the generator reports, or nil when it succeeds.
    func failure() throws -> Failure? {
        do {
            _ = try generate()
            return nil
        } catch let failure as Failure {
            return failure
        }
    }
}
