import Foundation
import MocksmithGeneration
import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion

let markerOrder = ["AnyObject", "Sendable", "Actor", "~Copyable", "NSObjectProtocol"]
let markerNames = Set(markerOrder)
/// The modules whose source the build plugin cannot pass.
let unreadableModules = "binary, SDK, and precompiled modules are unsupported; in an Xcode project, so are package products and targets with a custom module name"
/// Reports each parsed source on standard error, so tests can prove that a
/// cache hit skipped parsing.
let traceParsing = ProcessInfo.processInfo.environment["MOCKSMITH_GENERATOR_TRACE_PARSING"] == "1"

struct PreparedMock {
    let input: MockGenerationInput
    let generator: MockGenerator
    let warnings: [SourceDiagnostic]
}

struct DeclarationID: Hashable, CustomStringConvertible {
    let module: String
    /// Without the backticks that may surround it.
    let name: String

    var description: String {
        "\(module).\(name)"
    }
}

struct SourceUnit {
    let module: String
    let path: String
    let tree: SourceFileSyntax
    /// Every module imported at top level, including inside `#if` clauses,
    /// whose conditions the generator cannot evaluate.
    let importedModules: Set<String>
    /// The imported modules this file re-exports with `@_exported import`.
    let exportedModules: Set<String>
    let imports: CodeBlockItemListSyntax
    private let locations: LazySourceLocations

    init(module: String, path: String, tree: SourceFileSyntax, imports: CodeBlockItemListSyntax) {
        self.module = module
        self.path = path
        self.tree = tree
        importedModules = importedModuleNames(in: imports, exportedOnly: false)
        exportedModules = importedModuleNames(in: imports, exportedOnly: true)
        self.imports = imports
        locations = LazySourceLocations(path: path, tree: tree)
    }

    func location(of node: some SyntaxProtocol) -> SourceDiagnostic.Location {
        let location = locations.converter.location(for: node.positionAfterSkippingLeadingTrivia)
        return .init(path: path, line: location.line, column: location.column)
    }
}

/// Builds the line table for a file on first use and shares it across every
/// diagnostic reported against that file.
final class LazySourceLocations {
    private(set) lazy var converter = SourceLocationConverter(fileName: path, tree: tree)
    private let path: String
    private let tree: SourceFileSyntax

    init(path: String, tree: SourceFileSyntax) {
        self.path = path
        self.tree = tree
    }
}

struct ProtocolRecord {
    let id: DeclarationID
    let declaration: ProtocolDeclSyntax
    let unit: Int
}

struct AliasRecord {
    let id: DeclarationID
    let declaration: TypeAliasDeclSyntax
    let unit: Int
}

enum AccessLevel: String {
    case internalAccess = "internal"
    case package
    case `public`

    static func read(from record: ProtocolRecord, units: [SourceUnit]) throws -> Self {
        let modifiers = Set(record.declaration.modifiers.map(\.name.text))
        if modifiers.contains("private") || modifiers.contains("fileprivate") {
            throw GeneratorError.source(
                units[record.unit].location(of: record.declaration),
                "@Mockable build plugin generation requires an internal, package, or public top-level protocol"
            )
        }
        if modifiers.contains("public") {
            return .public
        }
        if modifiers.contains("package") {
            return .package
        }
        return .internalAccess
    }
}

struct TypeReference {
    let module: String?
    let name: String
    let hasGenericArguments: Bool
}

enum ResolvedDeclaration: Hashable {
    case protocolDecl(DeclarationID)
    case alias(DeclarationID)
}

/// A protocol or alias with everything it inherits, parents first.
struct InheritanceClosure {
    private(set) var protocols: [ProtocolRecord] = []
    private(set) var aliases: [AliasRecord] = []
    private(set) var markers = Set<String>()
    /// Whether requirements declared at the end of this closure are isolated to a
    /// global actor, which Swift also infers from inherited protocols.
    private(set) var isGlobalActorIsolated = false
    private var protocolIDs = Set<DeclarationID>()
    private var aliasIDs = Set<DeclarationID>()

    init() {}

    init(marker: String) {
        markers = [marker]
    }

    /// Keeps the first occurrence of each declaration, matching a depth-first
    /// walk that skips already visited declarations.
    mutating func append(_ other: Self) {
        for record in other.protocols where protocolIDs.insert(record.id).inserted {
            protocols.append(record)
        }
        for record in other.aliases where aliasIDs.insert(record.id).inserted {
            aliases.append(record)
        }
        markers.formUnion(other.markers)
        isGlobalActorIsolated = isGlobalActorIsolated || other.isGlobalActorIsolated
    }

    mutating func append(_ record: ProtocolRecord) {
        if isNonisolated(record.declaration.modifiers) {
            isGlobalActorIsolated = false
        } else if hasGlobalActor(record.declaration.attributes) {
            isGlobalActorIsolated = true
        }
        if protocolIDs.insert(record.id).inserted {
            protocols.append(record)
        }
    }

    mutating func append(_ record: AliasRecord) {
        if aliasIDs.insert(record.id).inserted {
            aliases.append(record)
        }
    }
}

struct FlattenedProtocol {
    let records: [ProtocolRecord]
    let aliases: [AliasRecord]
    /// The source text of each requirement.
    let members: [String]
    let markers: Set<String>
    let attributes: [AttributeSyntax]
    let whereRequirements: [String]
}

final class Scanner {
    private struct SourceKey: Hashable {
        let module: String
        let path: String
    }

    private let targetModule: String
    private let target: SourceSnapshot
    private let modules: [ModuleInput]
    private var units: [SourceUnit] = []
    private let availableSourceModules: Set<String>
    /// Whether any root mock inherits requirements, which is the only case that
    /// needs sources beyond the target module's own `@Mockable` candidates.
    let usesDependencySources: Bool
    private var protocols: [DeclarationID: [ProtocolRecord]] = [:]
    private var aliases: [DeclarationID: [AliasRecord]] = [:]
    private var classes = Set<DeclarationID>()
    /// Sources not parsed as candidates, by module, read when resolution first
    /// consults the module and parsed on demand. The modules read are the only
    /// dependencies whose sources can affect the generated mocks.
    private var remainingSources: [String: [SourceInput]] = [:]
    /// Unparsed sources by module and by a name they may declare.
    private var declarationIndex: [String: [String: [SourceInput]]] = [:]
    private var loadedSources = Set<SourceKey>()
    private var reexports: [String: Set<String>] = [:]
    private var closures: [ResolvedDeclaration: InheritanceClosure] = [:]
    private var resolving = Set<ResolvedDeclaration>()
    private var memberKeys: [SyntaxIdentifier: String] = [:]
    private var memberTexts: [SyntaxIdentifier: String] = [:]

    /// Parses only the target module's candidates; other sources are read
    /// from `arguments` when inherited-protocol resolution needs them.
    init(arguments: Arguments, snapshot: SourceSnapshot) throws {
        targetModule = arguments.targetModule
        target = snapshot
        modules = arguments.modules
        availableSourceModules = Set(snapshot.modules)

        let targetCandidates = Self.parse(snapshot.contents, onlyMockableCandidates: true)
        try validateBuildPluginDeclarations(targetCandidates)
        usesDependencySources = targetCandidates.contains(where: requiresDependencySources)
        register(targetCandidates)
    }

    /// The sources of `module` that resolution may parse, read on first use.
    /// Direct mocks never need sources beyond their own candidates.
    private func remainingSources(of module: String) throws -> [SourceInput] {
        if let sources = remainingSources[module] {
            return sources
        }
        let sources = if !usesDependencySources {
            [SourceInput]()
        } else if module == targetModule {
            target.contents + target.typeSources
        } else {
            try SourceSnapshot.read(modules.filter { $0.name == module })
        }
        remainingSources[module] = sources
        return sources
    }

    private func load(_ sources: [SourceInput]) {
        register(Self.parse(sources.filter { !loadedSources.contains(SourceKey(module: $0.module, path: $0.path)) }))
    }

    /// Parses the sources of `module` that may declare `name`. The module's
    /// sources are indexed lexically on first use; files whose declarations
    /// cannot be read that way are parsed immediately.
    private func loadDeclarations(named name: String, in module: String) throws {
        if declarationIndex[module] == nil {
            var index: [String: [SourceInput]] = [:]
            var unindexed: [SourceInput] = []
            for input in try remainingSources(of: module) where !loadedSources.contains(SourceKey(module: input.module, path: input.path)) {
                guard let names = declaredNames(in: input.source) else {
                    unindexed.append(input)
                    continue
                }
                for name in names {
                    index[name, default: []].append(input)
                }
            }
            declarationIndex[module] = index
            load(unindexed)
        }
        load(declarationIndex[module]?.removeValue(forKey: name) ?? [])
    }

    /// The modules that `module` makes visible to its importers through
    /// `@_exported import`, transitively.
    private func reexportedModules(of module: String) throws -> Set<String> {
        var result = Set<String>()
        var pending = [module]
        while let next = pending.popLast() {
            for exported in try directlyReexportedModules(of: next) where result.insert(exported).inserted {
                pending.append(exported)
            }
        }
        return result
    }

    private func directlyReexportedModules(of module: String) throws -> Set<String> {
        if let modules = reexports[module] {
            return modules
        }
        try load(remainingSources(of: module).filter { containsText("@_exported", in: $0.source) })
        let modules = Set(units.filter { $0.module == module }.flatMap(\.exportedModules))
        reexports[module] = modules
        return modules
    }

    private func register(_ parsed: [SourceUnit]) {
        for unit in parsed {
            let unitIndex = units.count
            units.append(unit)
            loadedSources.insert(SourceKey(module: unit.module, path: unit.path))
            for item in unit.tree.statements {
                if let declaration = item.item.as(ProtocolDeclSyntax.self) {
                    let record = ProtocolRecord(
                        id: .init(module: unit.module, name: plainName(declaration.name.text)),
                        declaration: declaration,
                        unit: unitIndex
                    )
                    protocols[record.id, default: []].append(record)
                } else if let declaration = item.item.as(TypeAliasDeclSyntax.self) {
                    let record = AliasRecord(
                        id: .init(module: unit.module, name: plainName(declaration.name.text)),
                        declaration: declaration,
                        unit: unitIndex
                    )
                    aliases[record.id, default: []].append(record)
                } else if let declaration = item.item.as(ClassDeclSyntax.self) {
                    classes.insert(.init(module: unit.module, name: plainName(declaration.name.text)))
                }
            }
        }
    }

    private static func parse(
        _ sources: [SourceInput],
        onlyMockableCandidates: Bool = false
    ) -> [SourceUnit] {
        var units: [SourceUnit] = []
        for input in sources {
            if onlyMockableCandidates {
                guard containsText("Mockable", in: input.source) else {
                    continue
                }
            }
            if traceParsing {
                FileHandle.standardError.write(Data("MocksmithGenerator: parsed \(input.path)\n".utf8))
            }
            let tree = Parser.parse(source: input.source)
            units.append(
                SourceUnit(module: input.module, path: input.path, tree: tree, imports: importStatements(in: tree.statements))
            )
        }
        return units
    }

    func render(cached: GenerationCache?, identity: ExecutableIdentity?) throws -> GenerationCache {
        let roots = protocols.values
            .flatMap(\.self)
            .filter {
                $0.id.module == targetModule
                    && hasAttribute(named: "Mockable", in: $0.declaration.attributes)
                    && (hasCustomInheritance($0.declaration) || requestsBuildPlugin($0.declaration))
            }
            .sorted {
                if $0.id.name != $1.id.name {
                    return $0.id.name < $1.id.name
                }
                return units[$0.unit].path < units[$1.unit].path
            }

        var preparedMocks: [String: [PreparedMock]] = [:]
        var contributingUnits: [String: Set<Int>] = [:]
        for root in roots {
            try loadDeclarations(named: root.id.name, in: root.id.module)
            if protocols[root.id]?.count != 1 {
                throw sourceError(at: root, "ambiguous top-level protocol '\(root.id.name)' in module '\(root.id.module)'")
            }
            let access = try AccessLevel.read(from: root, units: units)
            let flattened = try flatten(root)
            let path = units[root.unit].path
            try preparedMocks[path, default: []].append(prepareMock(root: root, access: access, flattened: flattened))

            contributingUnits[path, default: []].formUnion(flattened.records.map(\.unit) + flattened.aliases.map(\.unit))
        }

        var files: [String: GeneratedFile] = [:]
        for (path, mocks) in preparedMocks {
            let input = FileGenerationInput(
                mocks: mocks.map(\.input),
                imports: imports(of: contributingUnits[path] ?? [], isPublic: mocks.contains { !$0.input.access.isEmpty })
            )
            // Locations may move without changing the input, so keep the fresh warnings.
            let warnings = mocks.flatMap(\.warnings)
            if let identity, let cached, cached.generator == identity, cached.targetModule == targetModule,
               let file = cached.files[path], file.input == input {
                files[path] = GeneratedFile(input: input, source: file.source, warnings: warnings)
                continue
            }
            let sections = mocks.map { $0.generator.render() }
            let imports = input.imports.joined(separator: "\n")
            let source = "\(emptyGeneratedFile)\(imports)\n\n\(sections.joined(separator: "\n\n"))\n"
            files[path] = GeneratedFile(input: input, source: source, warnings: warnings)
        }
        let dependencies = remainingSources.keys.filter { $0 != targetModule }.sorted()
        let snapshot = usesDependencySources
            ? target.including(dependencies, contents: dependencies.flatMap { remainingSources[$0] ?? [] })
            : target
        return GenerationCache(
            generator: identity, targetModule: targetModule, snapshot: snapshot,
            usesDependencySources: usesDependencySources, files: files
        )
    }

    /// The import statements mocks need for declarations from these units.
    private func imports(of contributingUnits: Set<Int>, isPublic: Bool) -> [String] {
        var imports = GeneratedImports(isPublic: isPublic)
        for unit in contributingUnits.map({ units[$0] }) {
            if unit.module != targetModule {
                imports.insert(parentModule: unit.module)
            }
            imports.insert(importStatements(in: unit.imports, excluding: targetModule), fromTarget: unit.module == targetModule)
        }
        return imports.statements
    }

    private func flatten(_ root: ProtocolRecord) throws -> FlattenedProtocol {
        let closure = try inheritanceClosure(of: root)
        let orderedProtocols = closure.protocols

        var memberOrder: [String] = []
        var membersByKey: [String: MemberBlockItemSyntax] = [:]
        var attributes: [AttributeSyntax] = []
        var seenAttributes = Set<String>()
        var whereRequirements: [String] = []
        var seenRequirements = Set<String>()
        var nonisolatedKeys = Set<String>()
        var mergedKeys = Set<String>()
        var isGlobalActorIsolated = closure.isGlobalActorIsolated

        for record in orderedProtocols {
            let recordClosure = try inheritanceClosure(of: record)
            isGlobalActorIsolated = isGlobalActorIsolated || recordClosure.isGlobalActorIsolated
            let isIsolated = recordClosure.isGlobalActorIsolated || recordClosure.markers.contains("Actor")
            let recordMembers = record.declaration.memberBlock.members
            let synchronousKeys = Set(recordMembers.lazy.filter { !isAsyncFunction($0.decl) }.map(cachedMemberKey))
            for member in recordMembers {
                var key = cachedMemberKey(member)
                // One protocol cannot restate its own requirement, so this is an overload.
                if isAsyncFunction(member.decl), synchronousKeys.contains(key) {
                    key += " async"
                }
                if requiresNonisolatedWitness(member.decl, inIsolatedProtocol: isIsolated) {
                    nonisolatedKeys.insert(key)
                }
                if let inherited = membersByKey[key] {
                    mergedKeys.insert(key)
                    membersByKey[key] = mergeRequirements(inherited, member)
                } else {
                    memberOrder.append(key)
                    membersByKey[key] = member
                }
            }
            for element in record.declaration.attributes {
                // Only the root's own SPI group applies to its mock.
                guard let attribute = element.as(AttributeSyntax.self),
                      isRelevant(attribute) || (record.id == root.id && simpleName(attribute.attributeName.trimmedDescription) == "_spi") else {
                    continue
                }
                let text = attribute.trimmedDescription
                if seenAttributes.insert(text).inserted {
                    attributes.append(attribute)
                }
            }
            for requirement in record.declaration.genericWhereClause?.requirements ?? [] where typeInheritedBySelf(requirement) == nil {
                // The element's own text would include its trailing comma.
                let text = requirement.requirement.trimmedDescription
                if seenRequirements.insert(text).inserted {
                    whereRequirements.append(text)
                }
            }
        }

        let isActor = closure.markers.contains("Actor")
        let members = memberOrder.compactMap { key -> String? in
            guard let member = membersByKey[key] else {
                return nil
            }
            // A witness takes the isolation of the mock or of the declaration it
            // comes from, which only some of the inherited protocols may share.
            if nonisolatedKeys.contains(key), isActor || isGlobalActorIsolated || hasGlobalActor(member.decl) {
                return memberText(nonisolatedRequirement(member.decl, inActor: isActor))
            }
            return mergedKeys.contains(key) ? memberText(member.decl) : cachedMemberText(member)
        }
        return FlattenedProtocol(
            records: orderedProtocols,
            aliases: closure.aliases,
            members: members,
            markers: closure.markers,
            attributes: attributes,
            whereRequirements: whereRequirements
        )
    }

    /// Shared parents are resolved once per run rather than once per mock.
    private func inheritanceClosure(of record: ProtocolRecord) throws -> InheritanceClosure {
        let node = ResolvedDeclaration.protocolDecl(record.id)
        if let closure = closures[node] {
            return closure
        }
        guard resolving.insert(node).inserted else {
            throw sourceError(at: record, "protocol inheritance cycle involving '\(record.id)'")
        }
        defer { resolving.remove(node) }

        var closure = InheritanceClosure()
        for inherited in inheritedTypes(of: record.declaration) {
            for reference in try references(in: inherited, unit: record.unit) {
                try rejectSuperclass(reference, of: record)
                try closure.append(inheritanceClosure(of: reference, from: record.unit))
            }
        }
        closure.append(record)
        closures[node] = closure
        return closure
    }

    private func rejectSuperclass(_ reference: TypeReference, of record: ProtocolRecord) throws {
        guard !markerNames.contains(reference.name), try isClass(reference, from: record.unit) else {
            return
        }
        throw sourceError(at: record, "superclass constraint '\(reference.name)' of protocol '\(record.id.name)' is not supported")
    }

    /// Whether a reference names `NSObject` or a class in the modules it can reach.
    private func isClass(_ reference: TypeReference, from unit: Int) throws -> Bool {
        let modules = reference.module.map { [$0] } ?? [units[unit].module] + units[unit].importedModules.sorted()
        for module in modules where availableSourceModules.contains(module) {
            try loadDeclarations(named: reference.name, in: module)
            let id = DeclarationID(module: module, name: reference.name)
            if protocols[id] != nil || aliases[id] != nil {
                return false
            }
            if classes.contains(id) {
                return true
            }
        }
        return reference.name == "NSObject"
    }

    private func inheritanceClosure(of record: AliasRecord) throws -> InheritanceClosure {
        let node = ResolvedDeclaration.alias(record.id)
        if let closure = closures[node] {
            return closure
        }
        if record.declaration.genericParameterClause != nil || record.declaration.genericWhereClause != nil {
            throw sourceError(at: record, "generic protocol-composition alias '\(record.id)' is not supported")
        }
        guard resolving.insert(node).inserted else {
            throw sourceError(at: record, "protocol-composition alias cycle involving '\(record.id)'")
        }
        defer { resolving.remove(node) }

        var closure = InheritanceClosure()
        for reference in try references(in: record.declaration.initializer.value, unit: record.unit) {
            try closure.append(inheritanceClosure(of: reference, from: record.unit))
        }
        closure.append(record)
        closures[node] = closure
        return closure
    }

    private func inheritanceClosure(of reference: TypeReference, from unit: Int) throws -> InheritanceClosure {
        if markerNames.contains(reference.name) {
            return InheritanceClosure(marker: reference.name)
        }
        if reference.hasGenericArguments {
            throw GeneratorError.source(
                units[unit].location(of: units[unit].tree),
                "generic inherited protocol references are not supported: '\(reference.name)'"
            )
        }
        switch try resolve(reference, from: unit) {
            case let .protocolDecl(id):
                return try inheritanceClosure(of: uniqueProtocol(id, referencedFrom: unit))
            case let .alias(id):
                return try inheritanceClosure(of: uniqueAlias(id, referencedFrom: unit))
        }
    }

    private func cachedMemberKey(_ member: MemberBlockItemSyntax) -> String {
        if let key = memberKeys[member.id] {
            return key
        }
        let key = memberKey(member.decl)
        memberKeys[member.id] = key
        return key
    }

    private func cachedMemberText(_ member: MemberBlockItemSyntax) -> String {
        if let text = memberTexts[member.id] {
            return text
        }
        let text = memberText(member.decl)
        memberTexts[member.id] = text
        return text
    }

    private func memberText(_ declaration: DeclSyntax) -> String {
        indent(declaration.trimmedDescription, by: 4)
    }

    private func resolve(_ reference: TypeReference, from unit: Int) throws -> ResolvedDeclaration {
        if let module = reference.module {
            guard availableSourceModules.contains(module) else {
                throw GeneratorError.source(
                    units[unit].location(of: units[unit].tree),
                    "inherited protocol '\(module).\(reference.name)' has no readable source available; \(unreadableModules)"
                )
            }
            try loadDeclarations(named: reference.name, in: module)
            return try resolvedDeclaration(.init(module: module, name: reference.name), referencedFrom: unit)
        }

        let local = DeclarationID(module: units[unit].module, name: reference.name)
        try loadDeclarations(named: reference.name, in: local.module)
        if protocols[local] != nil || aliases[local] != nil {
            return try resolvedDeclaration(local, referencedFrom: unit)
        }

        let directlyImported = units[unit].importedModules.filter(availableSourceModules.contains)
        let importedModules = try directlyImported
            .union(directlyImported.flatMap { try reexportedModules(of: $0) })
            .filter(availableSourceModules.contains)
        for module in importedModules {
            try loadDeclarations(named: reference.name, in: module)
        }
        let candidates = importedModules
            .map { DeclarationID(module: $0, name: reference.name) }
            .filter { protocols[$0] != nil || aliases[$0] != nil }
            .sorted { $0.description < $1.description }

        guard candidates.count == 1, let candidate = candidates.first else {
            let detail = candidates.isEmpty
                ? "cannot resolve inherited protocol or composition alias '\(reference.name)' in target module '\(targetModule)' or its reachable SwiftPM source dependencies; \(unreadableModules)"
                : "ambiguous inherited name '\(reference.name)': \(candidates.map(\.description).joined(separator: ", "))"
            throw GeneratorError.source(units[unit].location(of: units[unit].tree), detail)
        }
        return try resolvedDeclaration(candidate, referencedFrom: unit)
    }

    private func resolvedDeclaration(_ id: DeclarationID, referencedFrom unit: Int) throws -> ResolvedDeclaration {
        let protocolCount = protocols[id]?.count ?? 0
        let aliasCount = aliases[id]?.count ?? 0
        guard protocolCount + aliasCount == 1 else {
            let message = protocolCount + aliasCount == 0
                ? "cannot resolve inherited name '\(id)'"
                : "ambiguous inherited declaration '\(id)'"
            throw GeneratorError.source(units[unit].location(of: units[unit].tree), message)
        }
        return protocolCount == 1 ? .protocolDecl(id) : .alias(id)
    }

    private func uniqueProtocol(_ id: DeclarationID, referencedFrom unit: Int) throws -> ProtocolRecord {
        guard let values = protocols[id], values.count == 1, let value = values.first else {
            throw GeneratorError.source(units[unit].location(of: units[unit].tree), "ambiguous protocol '\(id)'")
        }
        return value
    }

    private func uniqueAlias(_ id: DeclarationID, referencedFrom unit: Int) throws -> AliasRecord {
        guard let values = aliases[id], values.count == 1, let value = values.first else {
            throw GeneratorError.source(units[unit].location(of: units[unit].tree), "ambiguous typealias '\(id)'")
        }
        return value
    }

    private func references(in type: TypeSyntax, unit: Int) throws -> [TypeReference] {
        if markerNames.contains(simpleName(type.trimmedDescription)) {
            return [.init(module: nil, name: simpleName(type.trimmedDescription), hasGenericArguments: false)]
        }
        if let composition = type.as(CompositionTypeSyntax.self) {
            return try composition.elements.flatMap { try references(in: $0.type, unit: unit) }
        }
        if let identifier = type.as(IdentifierTypeSyntax.self) {
            return [
                .init(
                    module: nil,
                    name: plainName(identifier.name.text),
                    hasGenericArguments: identifier.genericArgumentClause != nil
                )
            ]
        }
        if let member = type.as(MemberTypeSyntax.self),
           let base = member.baseType.as(IdentifierTypeSyntax.self),
           base.genericArgumentClause == nil {
            return [
                .init(
                    module: plainName(base.name.text),
                    name: plainName(member.name.text),
                    hasGenericArguments: member.genericArgumentClause != nil
                )
            ]
        }
        throw GeneratorError.source(
            units[unit].location(of: type),
            "unsupported inherited type syntax '\(type.trimmedDescription)'"
        )
    }

    private func prepareMock(
        root: ProtocolRecord,
        access: AccessLevel,
        flattened: FlattenedProtocol
    ) throws -> PreparedMock {
        let declaration = try hasCustomInheritance(root.declaration)
            ? resolvedProtocol(root: root, flattened: flattened)
            : root.declaration
        let input = MockGenerationInput(
            protocolSource: declaration.description,
            mockType: mockName(for: root.id.name),
            conformanceType: root.declaration.name.trimmedDescription,
            access: access == .internalAccess ? "" : access.rawValue + " ",
            isActor: flattened.markers.contains("Actor")
        )
        let generator = MockGenerator(
            protocolDecl: declaration,
            isActor: input.isActor,
            mockType: input.mockType,
            conformanceType: input.conformanceType,
            access: input.access
        )
        let context = BasicMacroExpansionContext(lexicalContext: [])
        let valid = generator.validate(in: context)
        var warnings: [SourceDiagnostic] = []
        for diagnostic in context.diagnostics {
            // Resolved requirements may come from several files. Anchor their diagnostics
            // to the annotated root, whose source is always available to the build system.
            // A direct protocol's own requirements can be named exactly.
            let location = units[root.unit].location(of: root.declaration)
            if diagnostic.diagMessage.severity == .error {
                let requirement = hasCustomInheritance(root.declaration) ? location : units[root.unit].location(of: diagnostic.node)
                throw GeneratorError.source(requirement, diagnostic.message)
            }
            warnings.append(SourceDiagnostic(location: location, message: diagnostic.message))
        }
        guard valid else {
            throw sourceError(at: root, "cannot generate mock for '\(root.id.name)'")
        }
        return PreparedMock(input: input, generator: generator, warnings: warnings)
    }

    private func resolvedProtocol(
        root: ProtocolRecord,
        flattened: FlattenedProtocol
    ) throws -> ProtocolDeclSyntax {
        let attributeLines = flattened.attributes.map(\.trimmedDescription)
        let carrierName = "__MocksmithResolved_\(sanitize(targetModule))_\(sanitize(root.id.name))"
        let primary = root.declaration.primaryAssociatedTypeClause?.trimmedDescription ?? ""
        let inherited = markerOrder.filter(flattened.markers.contains)
        let inheritance = inherited.isEmpty ? "" : ": " + inherited.joined(separator: ", ")
        let whereClause = flattened.whereRequirements.isEmpty
            ? ""
            : " where " + flattened.whereRequirements.joined(separator: ", ")
        let isolation = inheritsNonisolated(flattened.records) ? "nonisolated " : ""
        let source = """
        \(attributeLines.joined(separator: "\n"))
        private \(isolation)protocol \(carrierName)\(primary)\(inheritance)\(whereClause) {
        \(flattened.members.joined(separator: "\n"))
        }
        """
        let tree = Parser.parse(source: source)
        guard !tree.hasError,
              let declaration = tree.statements.first?.item.as(ProtocolDeclSyntax.self) else {
            throw sourceError(at: root, "cannot parse resolved protocol '\(root.id.name)'")
        }
        return declaration
    }

    /// A mock isolated by its module's default cannot conform to a nonisolated parent. Another module's
    /// default isolation is unknown, so its unannotated protocols count too: a nonisolated mock also
    /// satisfies isolated requirements. Any attribute that could name a global actor keeps its isolation.
    private func inheritsNonisolated(_ records: [ProtocolRecord]) -> Bool {
        !records.contains { hasGlobalActor($0.declaration.attributes) }
            && records.contains { $0.id.module != targetModule || isNonisolated($0.declaration.modifiers) }
    }

    private func sourceError(at record: ProtocolRecord, _ message: String) -> GeneratorError {
        .source(units[record.unit].location(of: record.declaration), message)
    }

    private func sourceError(at record: AliasRecord, _ message: String) -> GeneratorError {
        .source(units[record.unit].location(of: record.declaration), message)
    }
}
