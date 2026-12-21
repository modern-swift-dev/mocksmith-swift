import Foundation
import MocksmithGeneratorCore

do {
    try generate(Arguments(Array(CommandLine.arguments.dropFirst())))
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
