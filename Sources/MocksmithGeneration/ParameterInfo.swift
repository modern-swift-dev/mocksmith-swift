import Foundation
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// Describes a generated member parameter and its matcher.
struct ParameterInfo {
    let external: String
    /// The parameter's name in generated code, from `localParameterNames(of:)`.
    let local: String
    let type: String
    let matcher: String
    let position: Int
    /// The generic parameters that a matcher for this parameter determines.
    let inferableNames: Set<String>
    /// The effects of an `@autoclosure` parameter, which is evaluated when the call
    /// is recorded, so its value is matched and recorded like any other argument.
    let autoclosureEffects: DeclaredEffects?
    /// The type that actions and answers receive. A closure that the requirement
    /// lets escape is `@escaping` there too, so a test can keep it.
    let deliveredType: String
    /// A `borrowing` binding is not implicitly copyable, so packing it into the
    /// recorded arguments aggregate needs an explicit copy.
    let isBorrowing: Bool
    let isInout: Bool

    /// Normalizes a declared function, initializer, or subscript parameter into
    /// the value its mock records and matches.
    init(
        declared parameter: FunctionParameterSyntax,
        position: Int,
        local: String,
        opaqueName: String?,
        replacements: [String: String],
        mockType: String
    ) {
        var type = opaqueName ?? rewriteType(recordedParameterType(parameter.type), replacements: replacements, mockType: mockType)
        if parameter.ellipsis != nil {
            type = "[\(type)]"
        }
        external = parameter.firstName.text
        self.local = local
        self.type = type
        matcher = "matching\(position)"
        self.position = position
        inferableNames = opaqueName.map { [$0] } ?? inferableTypeNames(in: recordedParameterType(parameter.type))
        let autoclosure = autoclosureType(parameter.type)
        autoclosureEffects = autoclosure.map { DeclaredEffects($0.effectSpecifiers, replacements: replacements, mockType: mockType) }
        // A recorded alias can only be recognized as a closure by its `@escaping`.
        let isEscapingAlias = autoclosure == nil
            && parameter.type.as(AttributedTypeSyntax.self).map { hasAttribute(named: "escaping", in: $0.attributes) } == true
        let isEscapingClosure = parameter.ellipsis == nil && (isEscapingAlias || isFunctionType(recordedParameterType(parameter.type)))
        deliveredType = (isEscapingClosure ? "@escaping " : "") + type
        isBorrowing = hasSpecifier(.borrowing, in: parameter.type)
        isInout = hasSpecifier(.inout, in: parameter.type)
    }

    /// The expression a witness records for this parameter.
    var argument: String {
        autoclosureEffects == nil ? local : "\(local)()"
    }

    /// The labeled element a witness stores in a multi-parameter arguments aggregate.
    var aggregateField: String {
        "\(argumentLabel(local)): \(isBorrowing ? "copy " : "")\(argument)"
    }

    var isPack: Bool {
        type.hasPrefix("repeat each ")
    }

    var packElement: String {
        isPack ? String(type.dropFirst("repeat ".count)) : type
    }

    var declaration: String {
        "\(external == "_" ? "_" : external) \(matcher): \(isPack ? "repeat Mocksmith::Parameter<\(packElement)>" : "Mocksmith::Parameter<\(type)>")"
    }

    var actionDeclaration: String {
        "\(external == "_" ? "_" : external) \(local): \(type)"
    }

    var argumentAccess: String {
        position == 0 ? "arguments" : "arguments.\(position)"
    }
}
