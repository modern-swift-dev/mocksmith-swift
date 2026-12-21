import Foundation
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// Describes a generated member parameter and its matcher.
struct ParameterInfo {
    let external: String
    let local: String
    let type: String
    let matcher: String
    let position: Int

    init(external: String, local: String, type: String, matcher: String, position: Int) {
        self.external = external
        self.local = local
        self.type = type
        self.matcher = matcher
        self.position = position
    }

    /// Normalizes a declared function, initializer, or subscript parameter into
    /// the value its mock records and matches.
    init(
        declared parameter: FunctionParameterSyntax,
        position: Int,
        unnamedLocal: String,
        opaqueName: String?,
        replacements: [String: String],
        mockType: String
    ) {
        let external = parameter.firstName.text
        var type = opaqueName ?? rewriteType(recordedParameterType(parameter.type), replacements: replacements, mockType: mockType)
        if parameter.ellipsis != nil {
            type = "[\(type)]"
        }
        self.init(
            external: external,
            local: parameter.secondName?.text ?? (external == "_" ? unnamedLocal : external),
            type: type,
            matcher: "matching\(position)",
            position: position
        )
    }

    var isPack: Bool {
        type.hasPrefix("repeat each ")
    }

    var packElement: String {
        isPack ? String(type.dropFirst("repeat ".count)) : type
    }

    var declaration: String {
        "\(external == "_" ? "_" : external) \(matcher): \(isPack ? "repeat Parameter<\(packElement)>" : "Parameter<\(type)>")"
    }

    var actionDeclaration: String {
        "\(external == "_" ? "_" : external) \(local): \(type)"
    }

    var argumentAccess: String {
        position == 0 ? "arguments" : "arguments.\(position)"
    }
}
