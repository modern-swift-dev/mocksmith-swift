import Foundation

package struct Arguments {
    package let outputDirectory: URL
    package let cache: URL
    package let targetModule: String
    package let modules: [ModuleInput]
    /// Where to write each target source's generated file. The build plugin
    /// names them, since it must declare them as build command outputs.
    package let outputs: [GeneratedOutput]

    package init(_ arguments: [String]) throws {
        var values = arguments
        if values.count == 1, values[0].hasPrefix("@") {
            let path = String(values[0].dropFirst())
            guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
                throw GeneratorError.usage("cannot read response file '\(path)'")
            }
            values = contents.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        }
        var outputDirectory: URL?
        var cache: URL?
        var targetModule: String?
        var modules: [ModuleInput] = []
        var outputs: [GeneratedOutput] = []
        var index = 0

        while index < values.count {
            switch values[index] {
                case "--output-directory":
                    index += 1
                    guard index < values.count else {
                        throw GeneratorError.usage("missing value after --output-directory")
                    }
                    outputDirectory = URL(fileURLWithPath: values[index], isDirectory: true)
                    index += 1
                case "--cache":
                    index += 1
                    guard index < values.count else {
                        throw GeneratorError.usage("missing value after --cache")
                    }
                    cache = URL(fileURLWithPath: values[index])
                    index += 1
                case "--target-module":
                    index += 1
                    guard index < values.count else {
                        throw GeneratorError.usage("missing value after --target-module")
                    }
                    targetModule = values[index]
                    index += 1
                case "--output":
                    guard index + 2 < values.count else {
                        throw GeneratorError.usage("missing source path and file name after --output")
                    }
                    outputs.append(GeneratedOutput(source: values[index + 1], fileName: values[index + 2]))
                    index += 3
                case "--module":
                    index += 1
                    guard index < values.count else {
                        throw GeneratorError.usage("missing module name after --module")
                    }
                    let name = values[index]
                    index += 1
                    var paths: [String] = []
                    while index < values.count, !values[index].hasPrefix("--") {
                        paths.append(values[index])
                        index += 1
                    }
                    guard !paths.isEmpty else {
                        throw GeneratorError.usage("--module \(name) has no source files")
                    }
                    modules.append(ModuleInput(name: name, paths: paths))
                default:
                    throw GeneratorError.usage("unknown argument '\(values[index])'")
            }
        }

        guard let outputDirectory else {
            throw GeneratorError.usage("missing --output-directory")
        }
        guard let targetModule else {
            throw GeneratorError.usage("missing --target-module")
        }
        guard modules.contains(where: { $0.name == targetModule }) else {
            throw GeneratorError.usage("target module '\(targetModule)' is not present in --module inputs")
        }

        self.outputDirectory = outputDirectory
        self.cache = cache ?? outputDirectory.appendingPathExtension("cache.json")
        self.targetModule = targetModule
        self.modules = modules
        self.outputs = outputs
    }
}

/// The generated file for one target source, named within the output directory.
package struct GeneratedOutput {
    package let source: String
    package let fileName: String
}

package struct ModuleInput {
    package let name: String
    package let paths: [String]
}
