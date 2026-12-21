import Foundation
import MocksmithGeneratorCore

do {
    for warning in try generate(Arguments(Array(CommandLine.arguments.dropFirst()))) {
        FileHandle.standardError.write(
            Data("\(warning.location.path):\(warning.location.line):\(warning.location.column): warning: \(warning.message)\n".utf8)
        )
    }
} catch let GeneratorError.usage(message) {
    FileHandle.standardError.write(Data("MocksmithGenerator: \(message)\n".utf8))
    exit(2)
} catch let GeneratorError.source(location, message) {
    FileHandle.standardError.write(
        Data("\(location.path):\(location.line):\(location.column): error: \(message)\n".utf8)
    )
    exit(1)
} catch let diagnostic as SourceDiagnostic {
    FileHandle.standardError.write(
        Data("\(diagnostic.location.path):\(diagnostic.location.line):\(diagnostic.location.column): error: \(diagnostic.message)\n".utf8)
    )
    exit(1)
} catch {
    FileHandle.standardError.write(Data("MocksmithGenerator: \(error)\n".utf8))
    exit(1)
}
