import SwiftSyntax

/// How a requirement relates to a member that an Objective-C mock inherits from `NSObject`.
enum NSObjectMember {
    /// The same member, which the witness must override.
    case overridden
    /// The same member, which only macOS has.
    case overriddenOnMacOS
    /// A member the mock cannot replace, or a different one that takes its name or selector.
    case conflicting

    private struct Signature {
        let type: String
        /// False for members that the Objective-C runtime and Swift casts call on any object,
        /// which would trap on an unstubbed mock.
        var isMockable = true
        /// False for members whose Objective-C selector is not their Swift name.
        var isSelectorName = true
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
        "perform(_:)": Signature(type: "(Selector?) -> Unmanaged<AnyObject>?", isSelectorName: false),
        "perform(_:with:)": Signature(type: "(Selector?, Any?) -> Unmanaged<AnyObject>?", isSelectorName: false),
        "perform(_:with:with:)": Signature(type: "(Selector?, Any?, Any?) -> Unmanaged<AnyObject>?", isSelectorName: false),
        "hashValue": Signature(type: "Int", isMockable: false, isSelectorName: false),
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
        let hasDefaultSelector = inObjectiveCProtocol && !Self.hasCustomSelector(attributes)
        func isSelector(_ name: String) -> Bool {
            Self.signatures[name]?.isSelectorName == true
        }
        if !isStatic, name == "className", type == "String" {
            self = .overriddenOnMacOS
        } else if !isStatic, let sameName, sameName.type == type {
            // The requirement of an `@objc` protocol must have the selector of the member.
            self = sameName.isMockable && (sameName.isSelectorName || !hasDefaultSelector) ? .overridden : .conflicting
        } else if !isStatic, isProperty, sameName != nil {
            self = .conflicting
        } else if isStatic, !isProperty, sameName?.type == type || isSelector(getterName) && Self.signatures[getterName].map({ "() -> \($0.type)" }) == type {
            self = .conflicting
        } else if hasDefaultSelector, [name, getterName, name + "()"].contains(where: isSelector) {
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
