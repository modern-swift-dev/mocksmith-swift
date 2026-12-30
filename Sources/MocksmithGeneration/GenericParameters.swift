import SwiftSyntax

/// The generic parameters that a witness and its helpers declare: those of the
/// requirement, then one for each opaque parameter.
struct GenericParameters {
    /// The rendered `<...>` clause, or an empty string without parameters.
    let clause: String
    /// The metatypes that select a specialization's channel, without packs.
    let types: String
    let packNames: [String]

    init(_ declared: GenericParameterClauseSyntax?, opaque: [(name: String, constraint: String)]) {
        let parameters = declared.map { Array($0.parameters) } ?? []
        // A parameter's own syntax includes the comma that separates it from the next one.
        let rendered = parameters.map { $0.with(\.trailingComma, nil).trimmedDescription }
            + opaque.map { "\($0.name): \($0.constraint)" }
        clause = rendered.isEmpty ? "" : "<\(rendered.joined(separator: ", "))>"
        types = (parameters.filter { $0.specifier == nil }.map(\.name.text) + opaque.map(\.name))
            .map { "\($0).self" }.joined(separator: ", ")
        packNames = parameters.filter { $0.specifier != nil }.map(\.name.text)
    }
}
