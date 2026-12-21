import Foundation

/// How Package.swift provided MocksmithGenerator, which decides the kind of
/// command that may run it.
enum GeneratorTool: Equatable {
    /// The bundled binary, which a prebuild command may run.
    case prebuilt
    /// An executable built by the package, which SwiftPM rejects in a prebuild
    /// command.
    case builtFromSource

    /// Classifies the resolved executable rather than reading the manifest's
    /// environment variable again: the manifest may have been evaluated, and
    /// cached, with a different environment than the plugin runs in.
    init(executable: URL) {
        self = executable.pathComponents.contains { $0.hasSuffix(".artifactbundle") } ? .prebuilt : .builtFromSource
    }
}
