import SwiftSyntax

/// The generic parameters that a witness and its helpers declare: those of the
/// requirement, then one for each opaque parameter.
struct GenericParameters {
    /// The rendered `<...>` clause, or an empty string without parameters.
    let clause: String
    /// The types that select a specialization's channel, without packs.
    let types: [String]
    let packNames: [String]
    /// The names of all of them, in order.
    let names: [String]

    init(
        _ declared: GenericParameterClauseSyntax?,
        opaque: [(name: String, constraint: String)],
        replacements: [String: String],
        mockType: String
    ) {
        let parameters = declared.map { Array($0.parameters) } ?? []
        // A parameter's own syntax includes the comma that separates it from the next one.
        let rendered = parameters.map { rewriteType($0.with(\.trailingComma, nil), replacements: replacements, mockType: mockType) }
            + opaque.map { "\($0.name): \($0.constraint)" }
        clause = rendered.isEmpty ? "" : "<\(rendered.joined(separator: ", "))>"
        types = parameters.filter { $0.specifier == nil }.map(\.name.text) + opaque.map(\.name)
        packNames = parameters.filter { $0.specifier != nil }.map(\.name.text)
        names = parameters.map(\.name.text) + opaque.map(\.name)
    }

    /// Metatype parameters for the generic parameters that the rest of a helper's
    /// signature cannot determine. The first one that the requirement's result
    /// mentions is labeled `returning`, unless the helper already uses that label.
    /// A stubbed value or error can determine a parameter in `handle`, but not every
    /// stub has both, so such a parameter keeps an optional metatype.
    func typeTokens(
        inferred: Set<String>,
        handle: Set<String>,
        result: Set<String>,
        usesReturningLabel: Bool
    ) -> [String] {
        var usesReturningLabel = usesReturningLabel
        return names.compactMap { name in
            let plainName = plainName(name)
            guard !inferred.contains(plainName) else {
                return nil
            }
            let label: String
            if result.contains(plainName), !usesReturningLabel {
                usesReturningLabel = true
                label = "returning"
            } else {
                label = typeTokenLabel(for: name)
            }
            return "\(label) _: \(name).Type" + (handle.contains(plainName) ? " = \(name).self" : "")
        }
    }
}

/// The label of the metatype parameter that selects the generic parameter `name`.
func typeTokenLabel(for name: String) -> String {
    let name = plainName(name)
    return escapedIdentifier(name.prefix(1).lowercased() + String(name.dropFirst()) + "Type")
}

/// The plain names of every type that `syntax` mentions.
func mentionedTypeNames(in syntax: some SyntaxProtocol?) -> Set<String> {
    TypeNameCollector.names(in: syntax, inferableOnly: false)
}

/// The plain names of the types that an argument of the type `syntax` determines.
/// `S.Element` does not determine `S`.
func inferableTypeNames(in syntax: some SyntaxProtocol?) -> Set<String> {
    TypeNameCollector.names(in: syntax, inferableOnly: true)
}

private final class TypeNameCollector: SyntaxVisitor {
    private let inferableOnly: Bool
    private var names = Set<String>()

    private init(inferableOnly: Bool) {
        self.inferableOnly = inferableOnly
        super.init(viewMode: .sourceAccurate)
    }

    static func names(in syntax: some SyntaxProtocol?, inferableOnly: Bool) -> Set<String> {
        guard let syntax else {
            return []
        }
        let collector = TypeNameCollector(inferableOnly: inferableOnly)
        collector.walk(syntax)
        return collector.names
    }

    override func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
        // A name with a module selector is never a generic parameter.
        if node.moduleSelector == nil {
            names.insert(plainName(node.name.text))
        }
        return .visitChildren
    }

    override func visit(_ node: MemberTypeSyntax) -> SyntaxVisitorContinueKind {
        guard inferableOnly, let base = node.baseType.as(IdentifierTypeSyntax.self), base.genericArgumentClause == nil else {
            return .visitChildren
        }
        if let arguments = node.genericArgumentClause {
            walk(arguments)
        }
        return .skipChildren
    }
}
