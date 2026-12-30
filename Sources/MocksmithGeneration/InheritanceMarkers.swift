import SwiftSyntax

/// Protocols of Swift that a mock conforms to without generated members, in the
/// order in which generated protocols list them.
package let markerOrder = ["AnyObject", "Sendable", "Actor", "Copyable", "~Copyable", "Escapable", "NSObjectProtocol"]

/// Every protocol that is known by name, including those that no mock supports.
package let markerNames = Set(markerOrder).union(unsupportedMarkers.keys)

private let unsupportedMarkers = [
    "~Escapable": "non-escapable types are not supported",
    "DistributedActor": "distributed actors are not supported"
]

/// The name of a marker without its module, such as `~Copyable` for
/// `~Swift.Copyable`, or nil when the type is something else.
package func markerName(_ type: TypeSyntax) -> String? {
    let suppressed = type.as(SuppressedTypeSyntax.self)
    let type = suppressed?.type ?? type
    guard let name = type.as(IdentifierTypeSyntax.self)?.name.text ?? type.as(MemberTypeSyntax.self)?.name.text,
          case let name = plainName(name) else {
        return nil
    }
    let marker = suppressed == nil ? name : "~\(name)"
    return markerNames.contains(marker) ? marker : nil
}

/// Why a protocol that inherits a marker has no mock, or nil when it can have one.
package func unsupportedInheritance(of marker: String, by protocolName: String) -> String? {
    unsupportedMarkers[marker].map { "protocol '\(protocolName)' inherits '\(marker)', but \($0)" }
}
