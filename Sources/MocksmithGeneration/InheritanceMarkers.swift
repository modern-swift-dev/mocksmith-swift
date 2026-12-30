import SwiftSyntax

/// A protocol of Swift or Foundation that is known by name. A mock conforms to it
/// without generated members, or cannot support it at all.
///
/// The cases are in the order in which generated protocols list them.
package enum Marker: String, CaseIterable, Codable {
    case anyObject = "AnyObject"
    case sendable = "Sendable"
    case actor = "Actor"
    case copyable = "Copyable"
    case noncopyable = "~Copyable"
    case escapable = "Escapable"
    case nonescapable = "~Escapable"
    case nsObjectProtocol = "NSObjectProtocol"
    case distributedActor = "DistributedActor"

    /// The marker that a type names, with or without its module, or nil when the
    /// type is something else.
    package init?(_ type: TypeSyntax) {
        let suppressed = type.as(SuppressedTypeSyntax.self)
        let type = suppressed?.type ?? type
        guard let name = type.as(IdentifierTypeSyntax.self)?.name.text ?? type.as(MemberTypeSyntax.self)?.name.text else {
            return nil
        }
        self.init(rawValue: (suppressed == nil ? "" : "~") + plainName(name))
    }

    /// Why a protocol that inherits this marker has no mock, or nil when it can have one.
    package func unsupportedInheritance(by protocolName: String) -> String? {
        let reason: String
        switch self {
            case .nonescapable: reason = "non-escapable types are not supported"
            case .distributedActor: reason = "distributed actors are not supported"
            case .anyObject,
                 .sendable,
                 .actor,
                 .copyable,
                 .noncopyable,
                 .escapable,
                 .nsObjectProtocol: return nil
        }
        return "protocol '\(protocolName)' inherits '\(rawValue)', but \(reason)"
    }
}
