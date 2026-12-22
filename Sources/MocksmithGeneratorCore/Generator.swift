import Foundation

/// Generates the mocks of `arguments.targetModule`, reusing the cache when its
/// inputs are unchanged, and returns the warnings for the generated mocks.
package func generate(_ arguments: Arguments) throws -> [SourceDiagnostic] {
    // Prebuild output directories are scanned as target inputs. The plugin keeps
    // this advisory cache outside that directory so it cannot become a resource.
    let cacheURL = arguments.cache
    let cached = (try? Data(contentsOf: cacheURL)).flatMap { try? JSONDecoder().decode(GenerationCache.self, from: $0) }
    let identity = ExecutableIdentity.current()
    let targetSnapshot = try SourceSnapshot(targetOf: arguments)
    func cacheMatches(_ snapshot: SourceSnapshot) -> Bool {
        identity != nil && cached?.generator == identity
            && cached?.targetModule == arguments.targetModule
            && cached?.usesDependencySources != nil && cached?.snapshot == snapshot
    }
    // When the previous run needed dependency sources, an identical snapshot of
    // the ones it read proves the target is unchanged too, so compare it before
    // parsing. Other modules, even when passed, cannot affect the result.
    let fullSnapshot = try cached.flatMap { $0.usesDependencySources == true ? $0.snapshot : nil }
        .map { try targetSnapshot.including($0.dependencies, from: arguments) }
    let generated: GenerationCache
    let cacheHit: Bool
    if let cached, cached.usesDependencySources == false, cacheMatches(targetSnapshot) {
        generated = cached
        cacheHit = true
    } else if let cached, let fullSnapshot, cacheMatches(fullSnapshot) {
        generated = cached
        cacheHit = true
    } else {
        // Parse the target's candidates first: direct mocks never need another
        // module's sources, so those files are read only when inheritance demands.
        let scanner = try Scanner(arguments: arguments, snapshot: targetSnapshot)
        generated = try scanner.render(cached: cached, identity: identity)
        cacheHit = false
    }
    try writeGeneratedFiles(generated.files, to: arguments.outputs, in: arguments.outputDirectory)
    if !cacheHit {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let cacheData = try encoder.encode(generated)
        try write(cacheData, to: cacheURL)
    }
    return generated.files.sorted { $0.key < $1.key }.flatMap(\.value.warnings)
}
