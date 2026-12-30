import SwiftSyntax

/// The access levels that a protocol, an extension, or a mock can state.
package enum AccessLevel: String, Codable {
    case `private`
    case `fileprivate`
    case `internal`
    case package
    case `public`

    /// The level that a declaration states, or nil when it has the default one.
    package init?(_ modifiers: DeclModifierListSyntax) {
        guard let level = modifiers.lazy.compactMap({ Self(rawValue: $0.name.text) }).first else {
            return nil
        }
        self = level
    }
}

extension AccessLevel? {
    /// The modifier before a generated declaration, with the space after it.
    var modifier: String {
        map { $0.rawValue + " " } ?? ""
    }
}
