import Foundation

package struct SourceDiagnostic: Error {
    package struct Location {
        package let path: String
        package let line: Int
        package let column: Int
    }

    package let location: Location
    package let message: String
}

package enum GeneratorError: Error {
    case usage(String)
    case source(SourceDiagnostic.Location, String)
}
