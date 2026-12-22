import Foundation
import PackagePlugin

@main struct MocksmithBuildPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) async throws -> [Command] {
        guard let currentModule = target.sourceModule else {
            return []
        }

        let sourceDependencies = target.recursiveTargetDependencies.compactMap(\.sourceModule)
        let executable = try context.tool(named: "MocksmithGenerator").url
        let tool = GeneratorTool(executable: executable)
        let modules: [SourceModuleTarget]
        switch tool {
            case .prebuilt:
                modules = try importedModules(of: currentModule, among: sourceDependencies, context: context)
            case .builtFromSource:
                // SwiftPM's native build system reruns build tool plugins only when the
                // file list or manifest changes, so an import scan could miss a new
                // import. Pass every reachable module instead: their files become inputs,
                // and the generator resolves inherited names only through actual imports.
                var seenModules = Set<String>()
                modules = ([currentModule] + sourceDependencies)
                    .filter { seenModules.insert($0.id).inserted }
                    .sorted { ($0.moduleName, $0.id) < ($1.moduleName, $1.id) }
        }

        let generatedDirectory = context.pluginWorkDirectoryURL.appending(component: "GeneratedSources")
        let cache = context.pluginWorkDirectoryURL.appending(component: "generation.cache.json")
        // The generator writes one file per target source, even one without mocks.
        let outputs = swiftSourceFiles(for: currentModule).map {
            (source: $0, fileName: generatedFileName(for: $0))
        }
        var arguments = [
            "--output-directory", generatedDirectory.path, "--cache", cache.path,
            "--target-module", currentModule.moduleName
        ]
        for output in outputs {
            arguments += ["--output", output.source.path, output.fileName]
        }
        var inputFiles = [URL]()
        var seenFiles = Set<URL>()

        for module in modules {
            let files = swiftSourceFiles(for: module)
                .filter { seenFiles.insert($0).inserted }
            guard !files.isEmpty else {
                continue
            }
            arguments += ["--module", module.moduleName]
            arguments += files.map(\.path)
            inputFiles += files
        }

        guard !inputFiles.isEmpty else {
            return []
        }
        // NSTask rejects more than 4096 arguments, which large dependency graphs
        // exceed; pass the list through a response file instead.
        // The file is an input so argument-only changes rerun the generator; rewrite
        // it only when its content changes so unchanged builds stay up to date.
        let argumentsFile = context.pluginWorkDirectoryURL.appending(component: "arguments.txt")
        let argumentsData = Data(arguments.joined(separator: "\n").utf8)
        if (try? Data(contentsOf: argumentsFile)) != argumentsData {
            try argumentsData.write(to: argumentsFile, options: .atomic)
        }
        arguments = ["@\(argumentsFile.path)"]
        inputFiles.append(argumentsFile)
        if tool == .prebuilt {
            // Xcode hashes per-target build commands in unordered dictionary order.
            // Prebuild results avoid that unstable cache key; the generator's content
            // cache preserves unchanged source timestamps across invocations.
            return [.prebuildCommand(
                displayName: "Generating Mocksmith mocks for \(target.name)",
                executable: executable,
                arguments: arguments,
                outputFilesDirectory: generatedDirectory
            )]
        }
        return [.buildCommand(
            displayName: "Generating Mocksmith mocks for \(target.name)",
            executable: executable,
            arguments: arguments,
            inputFiles: inputFiles,
            outputFiles: outputs.map { generatedDirectory.appending(component: $0.fileName) }
        )]
    }

    /// Every local dependency, and the external modules imported by a scanned
    /// module: the target, local modules it imports, and external modules
    /// already selected. SwiftPM and Xcode rerun the plugin after source edits
    /// wherever the prebuilt generator runs, so the scan stays current.
    private func importedModules(
        of currentModule: SourceModuleTarget,
        among sourceDependencies: [SourceModuleTarget],
        context: PluginContext
    ) throws -> [SourceModuleTarget] {
        let localTargetIDs = Set(context.package.targets.map(\.id))
        var seenModules = Set<String>()
        let localModules = ([currentModule] + sourceDependencies.filter { localTargetIDs.contains($0.id) })
            .filter { seenModules.insert($0.id).inserted }
        let externalModules = sourceDependencies
            .filter { !localTargetIDs.contains($0.id) }
            .sorted { ($0.moduleName, $0.id) < ($1.moduleName, $1.id) }
        let localModulesByName = Dictionary(grouping: localModules, by: \.moduleName)
        let externalModulesByName = Dictionary(grouping: externalModules, by: \.moduleName)

        var importScanner = ImportScanner(cacheURL: context.pluginWorkDirectoryURL.appending(component: "imports.cache.json"))
        var selectedModules = Dictionary(uniqueKeysWithValues: localModules.map { ($0.id, $0) })
        var scannedModules = Set<String>()
        var modulesToScan = [currentModule]
        while let module = modulesToScan.popLast() {
            guard scannedModules.insert(module.id).inserted else {
                continue
            }
            for importedModule in try importScanner.importedModuleNames(in: swiftSourceFiles(for: module)).sorted() {
                modulesToScan += localModulesByName[importedModule] ?? []
                guard let candidates = externalModulesByName[importedModule] else {
                    continue
                }
                for candidate in candidates where selectedModules[candidate.id] == nil {
                    selectedModules[candidate.id] = candidate
                    modulesToScan.append(candidate)
                }
            }
        }
        try importScanner.save()
        return selectedModules.values.sorted { ($0.moduleName, $0.id) < ($1.moduleName, $1.id) }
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

    private func swiftSourceFiles(for module: SourceModuleTarget) -> [URL] {
        module.sourceFiles
            .filter { $0.type == .source && $0.url.pathExtension == "swift" }
            .map(\.url)
            .sorted { $0.path < $1.path }
    }
}
