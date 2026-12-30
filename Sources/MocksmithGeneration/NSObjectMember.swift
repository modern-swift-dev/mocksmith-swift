import SwiftSyntax

/// How a requirement relates to a member that an Objective-C mock inherits from `NSObject`.
enum NSObjectMember {
    /// The same member, which the witness must override.
    case overridden
    /// A member the mock cannot replace, or a different one that takes its name or selector.
    case conflicting

    private struct Signature {
        let type: String
        /// False for members that the Objective-C runtime and Swift casts call on any object,
        /// which would trap on an unstubbed mock.
        var isMockable = true
    }

    private static let signatures = [
        "description": Signature(type: "String"),
        "debugDescription": Signature(type: "String"),
        "hash": Signature(type: "Int"),
        "isEqual(_:)": Signature(type: "(Any?) -> Bool"),
        "isEqual(to:)": Signature(type: "(Any?) -> Bool"),
        "copy()": Signature(type: "() -> Any"),
        "mutableCopy()": Signature(type: "() -> Any"),
        "value(forKey:)": Signature(type: "(String) -> Any?"),
        "setValue(_:forKey:)": Signature(type: "(Any?, String) -> Void"),
        "superclass": Signature(type: "AnyClass?", isMockable: false),
        "responds(to:)": Signature(type: "(Selector?) -> Bool", isMockable: false),
        "conforms(to:)": Signature(type: "(Protocol) -> Bool", isMockable: false),
        "isKind(of:)": Signature(type: "(AnyClass) -> Bool", isMockable: false),
        "isMember(of:)": Signature(type: "(AnyClass) -> Bool", isMockable: false),
        "isProxy()": Signature(type: "() -> Bool", isMockable: false)
    ]

    /// Returns nil for a requirement that is unrelated to `NSObject`. Only requirements of
    /// an `@objc` protocol have selectors, which conflict whatever their Swift types are.
    init?(_ declaration: DeclSyntax, inObjectiveCProtocol: Bool) {
        let name: String
        let type: String
        let modifiers: DeclModifierListSyntax
        let attributes: AttributeListSyntax
        if let function = declaration.as(FunctionDeclSyntax.self) {
            let parameters = function.signature.parameterClause.parameters
            let result = function.signature.returnClause.map { recordedType($0.type).trimmedDescription } ?? "Void"
            name = "\(function.name.text)(\(parameters.map { "\($0.firstName.text):" }.joined()))"
            type = "(\(parameters.map { recordedParameterType($0.type).trimmedDescription }.joined(separator: ", "))) -> \(result)"
            modifiers = function.modifiers
            attributes = function.attributes
        } else if let variable = declaration.as(VariableDeclSyntax.self), let binding = variable.bindings.first,
                  let annotation = binding.typeAnnotation {
            name = binding.pattern.trimmedDescription
            type = recordedType(annotation.type).trimmedDescription
            modifiers = variable.modifiers
            attributes = variable.attributes
        } else {
            return nil
        }

        // NSObject's class is an object too, so it has every member again as a class method.
        let isStatic = modifiers.contains { ["static", "class"].contains($0.name.text) }
        let isProperty = declaration.is(VariableDeclSyntax.self)
        let getterName = name.hasSuffix("()") ? String(name.dropLast(2)) : name
        let sameName = Self.signatures[name]
        if !isStatic, let sameName, sameName.type == type {
            self = sameName.isMockable ? .overridden : .conflicting
        } else if !isStatic, isProperty, sameName != nil {
            self = .conflicting
        } else if isStatic, !isProperty, sameName?.type == type || Self.signatures[getterName].map({ "() -> \($0.type)" }) == type {
            self = .conflicting
        } else if inObjectiveCProtocol, !Self.hasCustomSelector(attributes),
                  [name, getterName, name + "()"].contains(where: { Self.signatures[$0] != nil }) {
            self = .conflicting
        } else {
            return nil
        }
    }

    private static func hasCustomSelector(_ attributes: AttributeListSyntax) -> Bool {
        attributes.contains { element in
            element.as(AttributeSyntax.self).map { $0.attributeName.trimmedDescription == "objc" && $0.arguments != nil } ?? false
        }
    }
}
