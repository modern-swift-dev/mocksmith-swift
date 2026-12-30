#if canImport(XcodeProjectPlugin)
    import Foundation
    import PackagePlugin
    import XcodeProjectPlugin

    extension MocksmithBuildPlugin: XcodeBuildToolPlugin {
        /// Xcode leaves `XcodeTarget.dependencies` empty and exposes no package
        /// sources, so pass every target of the project: the generator reads only
        /// imported ones, and reports parents declared in packages.
        func createBuildCommands(context: XcodePluginContext, target: XcodeTarget) throws -> [Command] {
            let module = moduleName(of: target)
            // Targets may share a module name, such as one framework target per
            // platform, and may share files. The target's own module has only its files.
            let others = Dictionary(grouping: context.xcodeProject.targets, by: moduleName(of:))
                .filter { $0.key != module }
                .sorted { $0.key < $1.key }
            return try buildCommands(
                targetName: target.displayName,
                module: ModuleSources(name: module, files: swiftFiles(in: target.inputFiles)),
                dependencies: others.map { name, targets in
                    ModuleSources(
                        name: name,
                        files: Set(targets.flatMap { swiftFiles(in: $0.inputFiles) }).sorted { $0.path < $1.path }
                    )
                },
                executable: context.tool(named: "MocksmithGenerator").url,
                workDirectory: context.pluginWorkDirectoryURL
            )
        }

        /// The default `PRODUCT_MODULE_NAME`, `$(PRODUCT_NAME:c99extidentifier)`.
        /// Xcode doesn't expose build settings, so a custom module name is unknown here.
        private func moduleName(of target: XcodeTarget) -> String {
            let name = target.product?.name ?? target.displayName
            return String(name.enumerated().map { index, character in
                character.isLetter || (index > 0 && character.isNumber) ? character : "_"
            })
        }
    }
#endif
