import Foundation
import SwiftParser
import SwiftSyntax

/// An identifier's name without the backticks that may surround it.
package func plainName(_ identifier: String) -> String {
    guard identifier.count > 2, identifier.hasPrefix("`"), identifier.hasSuffix("`") else {
        return identifier
    }
    return String(identifier.dropFirst().dropLast())
}

/// Spells a plain name as an identifier, in backticks when it needs them.
package func escapedIdentifier(_ name: String) -> String {
    name.isValidSwiftIdentifier(for: .variableName) ? name : "`\(name)`"
}

/// Spells a local name as a tuple or argument label, where Swift warns about
/// backticks around the keywords that don't need them.
func argumentLabel(_ localName: String) -> String {
    let name = plainName(localName)
    let isKeywordOrIdentifier = (name + "_").isValidSwiftIdentifier(for: .variableName)
    return isKeywordOrIdentifier ? name : "`\(name)`"
}

/// The name of the mock that a protocol named `protocolName` generates.
package func mockName(for protocolName: String) -> String {
    escapedIdentifier(plainName(protocolName) + "Mock")
}

/// The start of a member's channel names. Characters that only a raw identifier
/// can contain are replaced; the member's index keeps the full names unique.
func channelNamePrefix(for memberName: String) -> String {
    let prefix = "_mock_" + plainName(memberName)
    guard !prefix.isValidSwiftIdentifier(for: .variableName) else {
        return prefix
    }
    return String(prefix.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" })
}

/// Escapes text that generated code places inside a string literal.
func escapedForStringLiteral(_ text: String) -> String {
    text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
}

/// The name of each parameter in generated code. A parameter keeps its declared
/// name unless that name is missing, repeated, `reserved`, or would hide a generic
/// parameter; it is then named after its position.
func localParameterNames(
    of parameters: [FunctionParameterSyntax],
    genericParameters: GenericParameterClauseSyntax?,
    positionalPrefix: String,
    reserved: Set<String> = []
) -> [String] {
    // `self` would hide the mock inside its own witness, and `inout`, `let`, and
    // `var` are the only keywords that cannot label a tuple element.
    let reserved = reserved.union(genericParameters?.parameters.map { plainName($0.name.text) } ?? []).union(["_", "self", "Self", "inout", "let", "var"])
    let declared = parameters.map { plainName(($0.secondName ?? $0.firstName).text) }
    return declared.enumerated().map { position, name in
        if !reserved.contains(name), declared.filter({ $0 == name }).count == 1 {
            return escapedIdentifier(name)
        }
        var positional = "\(positionalPrefix)\(position)"
        while declared.contains(positional) {
            positional = "_" + positional
        }
        return positional
    }
}

/// The declared parameters as a witness declares them: with the local names that
/// its body uses, generic parameters for opaque types, and unchanged argument labels. A nonescaping closure loses its
/// `borrowing`, which a witness may omit and the body could not forward.
func witnessParameterClause(
    _ clause: FunctionParameterClauseSyntax,
    localNames: [String],
    opaqueNames: [Int: String],
    isSubscript: Bool = false
) -> FunctionParameterClauseSyntax {
    var clause = clause
    clause.parameters = FunctionParameterListSyntax(zip(clause.parameters, localNames).enumerated().map { position, element in
        var (parameter, localName) = element
        if let opaqueName = opaqueNames[position] {
            parameter.type = replacingOpaqueType(parameter.type, with: opaqueName)
        }
        if isNonescapingClosure(parameter), hasSpecifier(.borrowing, in: parameter.type) {
            parameter.type = forwardedClosureType(parameter.type)
        }
        guard plainName((parameter.secondName ?? parameter.firstName).text) != plainName(localName) else {
            return parameter
        }
        if parameter.secondName == nil, isSubscript {
            // A subscript parameter's only name is not an argument label.
            parameter.firstName = .wildcardToken(leadingTrivia: parameter.firstName.leadingTrivia)
        }
        parameter.firstName.trailingTrivia = .space
        parameter.secondName = .identifier(localName)
        return parameter
    })
    return clause
}
