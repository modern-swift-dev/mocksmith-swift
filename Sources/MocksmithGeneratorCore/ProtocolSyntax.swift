import Foundation
import MocksmithGeneration
import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion

final class BuildPluginDeclarationVisitor: SyntaxVisitor {
    private var conditionalDepth = 0
    private(set) var conditionalDeclarations: [ProtocolDeclSyntax] = []
    private(set) var nestedDeclarations: [ProtocolDeclSyntax] = []

    override func visit(_ node: IfConfigDeclSyntax) -> SyntaxVisitorContinueKind {
        conditionalDepth += 1
        return .visitChildren
    }

    override func visitPost(_ node: IfConfigDeclSyntax) {
        conditionalDepth -= 1
    }

    /// Protocols cannot be declared in function, accessor, or closure bodies,
    /// so skip walking them.
    override func visit(_ node: CodeBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: ProtocolDeclSyntax) -> SyntaxVisitorContinueKind {
        if requestsBuildPlugin(node) {
            if conditionalDepth > 0 {
                conditionalDeclarations.append(node)
            } else if node.parent?.parent?.parent?.is(SourceFileSyntax.self) != true {
                nestedDeclarations.append(node)
            }
        }
        return .visitChildren
    }
}

func validateBuildPluginDeclarations(_ units: [SourceUnit]) throws {
    for unit in units {
        let visitor = BuildPluginDeclarationVisitor(viewMode: .sourceAccurate)
        visitor.walk(unit.tree)
        if let declaration = visitor.conditionalDeclarations.first {
            throw GeneratorError.source(
                unit.location(of: declaration),
                "@Mockable build plugin generation requires an unconditional top-level protocol"
            )
        }
        if let declaration = visitor.nestedDeclarations.first {
            throw GeneratorError.source(
                unit.location(of: declaration),
                "@Mockable build plugin generation requires an internal, package, or public top-level protocol"
            )
        }
    }
}

func requiresDependencySources(_ unit: SourceUnit) -> Bool {
    unit.tree.statements.contains {
        guard let declaration = $0.item.as(ProtocolDeclSyntax.self) else {
            return false
        }
        return hasAttribute(named: "Mockable", in: declaration.attributes)
            && mayInheritRequirements(declaration)
    }
}

/// Whether an inherited type may be declared in readable sources, which can also
/// declare protocols named like Swift's markers.
func mayInheritRequirements(_ declaration: ProtocolDeclSyntax) -> Bool {
    inheritedTypes(of: declaration).contains { !["AnyObject", "~Copyable"].contains(simpleName($0.trimmedDescription)) }
}

func hasCustomInheritance(_ declaration: ProtocolDeclSyntax) -> Bool {
    inheritedTypes(of: declaration).contains { !markerNames.contains(simpleName($0.trimmedDescription)) }
}

func requestsBuildPlugin(_ declaration: ProtocolDeclSyntax) -> Bool {
    declaration.attributes.contains {
        guard let attribute = $0.as(AttributeSyntax.self),
              simpleName(attribute.attributeName.trimmedDescription) == "Mockable" else {
            return false
        }
        return MockGenerationMode(attribute) == .buildPlugin
    }
}

func hasAttribute(named expected: String, in attributes: AttributeListSyntax) -> Bool {
    attributes.contains {
        guard let attribute = $0.as(AttributeSyntax.self) else {
            return false
        }
        return simpleName(attribute.attributeName.trimmedDescription) == expected
    }
}

func isRelevant(_ attribute: AttributeSyntax) -> Bool {
    let name = simpleName(attribute.attributeName.trimmedDescription)
    return name == "available" || name == "objc" || (name.hasSuffix("Actor") && name != "Mockable")
}

/// Whether an attribute names a global actor. Global actors have type names and
/// take no arguments; the generator cannot see where the attribute is declared.
func isGlobalActor(_ attribute: AttributeSyntax) -> Bool {
    let name = simpleName(attribute.attributeName.trimmedDescription)
    return attribute.arguments == nil && name.first?.isUppercase == true
        && !["Mockable", "MockNoncopyable"].contains(name) && !name.hasSuffix("Builder")
}

/// An attribute inside `#if` could name one too.
func hasGlobalActor(_ attributes: AttributeListSyntax) -> Bool {
    attributes.contains { $0.as(AttributeSyntax.self).map(isGlobalActor) ?? true }
}

func hasGlobalActor(_ declaration: DeclSyntax) -> Bool {
    declaration.asProtocol(WithAttributesSyntax.self).map { hasGlobalActor($0.attributes) } ?? false
}

func isNonisolated(_ modifiers: DeclModifierListSyntax) -> Bool {
    modifiers.contains { $0.name.tokenKind == .keyword(.nonisolated) }
}

/// Whether a requirement of a nonisolated protocol, or one that opts out of its
/// protocol's isolation, must have a witness without isolation.
func requiresNonisolatedWitness(_ declaration: DeclSyntax, inIsolatedProtocol: Bool) -> Bool {
    guard let modifiers = declaration.asProtocol(WithModifiersSyntax.self)?.modifiers else {
        return false
    }
    return isNonisolated(modifiers) || !inIsolatedProtocol && !hasGlobalActor(declaration)
}

/// Declares a requirement `nonisolated`, so that its witness does not take the
/// isolation of the mock. Static members and initializers of an actor never do.
func nonisolatedRequirement(_ declaration: DeclSyntax, inActor: Bool) -> DeclSyntax {
    func nonisolated(_ declaration: some DeclSyntaxProtocol & WithAttributesSyntax & WithModifiersSyntax) -> DeclSyntax {
        let isStatic = declaration.modifiers.contains { ["static", "class"].contains($0.name.text) }
        var declaration = declaration
        declaration.attributes = declaration.attributes.filter { $0.as(AttributeSyntax.self).map(isGlobalActor) != true }
        if !isNonisolated(declaration.modifiers), !(inActor && isStatic) {
            let modifier = DeclModifierSyntax(leadingTrivia: .space, name: .keyword(.nonisolated), trailingTrivia: .space)
            declaration.modifiers.insert(modifier, at: declaration.modifiers.startIndex)
        }
        return DeclSyntax(declaration)
    }
    if let function = declaration.as(FunctionDeclSyntax.self) {
        return nonisolated(function)
    }
    if let variable = declaration.as(VariableDeclSyntax.self) {
        return nonisolated(variable)
    }
    if let subscriptDecl = declaration.as(SubscriptDeclSyntax.self) {
        return nonisolated(subscriptDecl)
    }
    if let initializer = declaration.as(InitializerDeclSyntax.self), !inActor {
        return nonisolated(initializer)
    }
    return declaration
}

func simpleName(_ text: String) -> String {
    text.split(separator: ".").last.map(String.init) ?? text
}

func sanitize(_ value: String) -> String {
    String(value.unicodeScalars.map {
        CharacterSet.alphanumerics.contains($0) ? Character(String($0)) : "_"
    })
}

func indent(_ value: String, by spaces: Int) -> String {
    let prefix = String(repeating: " ", count: spaces)
    return value.split(separator: "\n", omittingEmptySubsequences: false)
        .map { prefix + $0 }
        .joined(separator: "\n")
}
