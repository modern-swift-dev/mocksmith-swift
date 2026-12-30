import Foundation
import PackagePlugin

@main struct MocksmithBuildPlugin: BuildToolPlugin {
    /// The Swift files the generator reads for one module.
    struct ModuleSources {
        let name: String
        let files: [URL]
    }

    func createBuildCommands(context: PluginContext, target: Target) async throws -> [Command] {
        guard let currentModule = target.sourceModule else {
            return []
        }

        var seenModules: Set<String> = [currentModule.id]
        let dependencies = target.recursiveTargetDependencies.compactMap(\.sourceModule)
            .filter { seenModules.insert($0.id).inserted }
            .sorted { ($0.moduleName, $0.id) < ($1.moduleName, $1.id) }
        return try buildCommands(
            targetName: target.name,
            module: ModuleSources(name: currentModule.moduleName, files: swiftFiles(in: currentModule.sourceFiles)),
            dependencies: dependencies.map { ModuleSources(name: $0.moduleName, files: swiftFiles(in: $0.sourceFiles)) },
            executable: context.tool(named: "MocksmithGenerator").url,
            workDirectory: context.pluginWorkDirectoryURL
        )
    }

    /// Generates the mocks of `module`. `dependencies` are the other modules whose
    /// source is available: the generator parses imports itself and reads only
    /// those that inherited names reach through them.
    func buildCommands(
        targetName: String,
        module: ModuleSources,
        dependencies: [ModuleSources],
        executable: URL,
        workDirectory: URL
    ) throws -> [Command] {
        // The generator writes one file per target source, even one without mocks.
        let outputs = module.files.map {
            (source: $0, fileName: generatedFileName(for: $0))
        }
        guard !outputs.isEmpty else {
            return []
        }

        let generatedDirectory = workDirectory.appending(component: "GeneratedSources")
        let cache = workDirectory.appending(component: "generation.cache.json")
        var arguments = [
            "--output-directory", generatedDirectory.path, "--cache", cache.path,
            "--target-module", module.name
        ]
        for output in outputs {
            arguments += ["--output", output.source.path, output.fileName]
        }
        let modules = ([module] + dependencies).filter { !$0.files.isEmpty }
        for module in modules {
            arguments += ["--module", module.name]
            arguments += module.files.map(\.path)
        }

        // NSTask rejects more than 4096 arguments, which large dependency graphs
        // exceed; pass the list through a response file instead.
        // The file is an input so argument-only changes rerun the generator; rewrite
        // it only when its content changes so unchanged builds stay up to date.
        let argumentsFile = workDirectory.appending(component: "arguments.txt")
        let argumentsData = Data(arguments.joined(separator: "\n").utf8)
        if (try? Data(contentsOf: argumentsFile)) != argumentsData {
            try argumentsData.write(to: argumentsFile, options: .atomic)
        }
        arguments = ["@\(argumentsFile.path)"]
        if GeneratorTool(executable: executable) == .prebuilt {
            // Xcode hashes per-target build commands in unordered dictionary order.
            // Prebuild results avoid that unstable cache key; the generator's content
            // cache preserves unchanged source timestamps across invocations.
            return [.prebuildCommand(
                displayName: "Generating Mocksmith mocks for \(targetName)",
                executable: executable,
                arguments: arguments,
                outputFilesDirectory: generatedDirectory
            )]
        }
        return [.buildCommand(
            displayName: "Generating Mocksmith mocks for \(targetName)",
            executable: executable,
            arguments: arguments,
            inputFiles: Set(modules.flatMap(\.files)).sorted { $0.path < $1.path } + [argumentsFile],
            outputFiles: outputs.map { generatedDirectory.appending(component: $0.fileName) }
        )]
    }

    /// The source's stem for readability and the FNV-1a hash of its path to
    /// keep names unique within the target. The generator writes where told.
    private func generatedFileName(for source: URL) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in source.path.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return "\(source.deletingPathExtension().lastPathComponent).\(String(hash, radix: 16)).generated.swift"
    }

    func swiftFiles(in files: FileList) -> [URL] {
        files
            .filter { $0.type == .source && $0.url.pathExtension == "swift" }
            .map(\.url)
            .sorted { $0.path < $1.path }
    }
}
