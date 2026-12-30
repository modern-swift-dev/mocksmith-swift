import Foundation
import MocksmithGeneration
import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion

/// The modules whose source the build plugin cannot pass.
let unreadableModules = "binary, SDK, and precompiled modules are unsupported; in an Xcode project, so are package products and targets with a custom module name"
/// The modules that declare the markers.
private let markerModules: Set = ["Swift", "_Concurrency", "Distributed", "ObjectiveC", "Foundation"]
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
    let importedModules: [ImportedModule]
    let imports: CodeBlockItemListSyntax
    private let locations: LazySourceLocations

    init(module: String, path: String, tree: SourceFileSyntax, imports: CodeBlockItemListSyntax) {
        self.module = module
        self.path = path
        self.tree = tree
        importedModules = MocksmithGeneratorCore.importedModules(in: imports)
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

extension AccessLevel {
    /// The access that the mock of a protocol has, where nothing stated means internal.
    static func read(from record: ProtocolRecord, units: [SourceUnit]) throws -> Self {
        switch Self(record.declaration.modifiers) {
            case .private,
                 .fileprivate:
                throw GeneratorError.source(
                    units[record.unit].location(of: record.declaration),
                    "@Mockable build plugin generation requires an internal, package, or public top-level protocol"
                )
            case .internal,
                 nil: .internal
            case .package: .package
            case .public: .public
        }
    }
}

struct TypeReference {
    let module: String?
    let name: String
    let hasGenericArguments: Bool
    let syntax: TypeSyntax

    /// The name as written, without generic arguments.
    var path: String {
        [module, name].compactMap(\.self).map(escapedIdentifier).joined(separator: ".")
    }
}

/// An alias that an extension declares, which could be one of a protocol.
struct ExtensionAlias {
    let extendedType: TypeSyntax
    let declaration: TypeAliasDeclSyntax
    let unit: Int
}

enum InheritedDeclaration {
    case protocolDecl(ProtocolRecord)
    case alias(AliasRecord)
    /// A protocol of Swift or Foundation whose requirements no mock needs.
    case marker(Marker)
}

enum ResolvedDeclaration: Hashable {
    case protocolDecl(DeclarationID)
    case alias(DeclarationID)
}

/// A protocol or alias with everything it inherits, parents first.
struct InheritanceClosure {
    private(set) var protocols: [ProtocolRecord] = []
    private(set) var aliases: [AliasRecord] = []
    private(set) var markers = Set<Marker>()
    /// Whether requirements declared at the end of this closure are isolated to a
    /// global actor, which Swift also infers from inherited protocols.
    private(set) var isGlobalActorIsolated = false
    private var protocolIDs = Set<DeclarationID>()
    private var aliasIDs = Set<DeclarationID>()

    init() {}

    init(marker: Marker) {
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

/// A type that a protocol declares for its requirements.
enum MemberType {
    case associatedType(DeclarationID)
    /// An alias that a protocol declares, in the file `unit`.
    case alias(TypeAliasDeclSyntax, unit: Int, owner: ProtocolRecord)
}

private func associatedTypeNames(in members: [String: MemberType]) -> Set<String> {
    var names = Set<String>()
    for case let (name, .associatedType) in members {
        names.insert(name)
    }
    return names
}

/// How names are looked up in a generated file, which has the imports of every
/// file that its mocks take requirements from.
struct GeneratedScope {
    let imports: [ImportedModule]
    /// Whether every contributing file is in the target and has the same imports,
    /// so that unqualified names mean the same in all of them.
    let isUniform: Bool
}

/// What public imports the signatures of public mocks could need.
struct ExposedTypes {
    /// Whether a type comes from a module with readable source.
    var includesImported = false
    /// Whether a type could come from any import.
    var includesUnknown = false
}

struct FlattenedProtocol {
    /// The annotated protocol as the generated file must spell it.
    let root: ProtocolDeclSyntax
    let records: [ProtocolRecord]
    let aliases: [AliasRecord]
    /// The source text of each requirement.
    let members: [String]
    /// In the order in which generated protocols list them.
    let markers: [Marker]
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
    /// Whether any root mock needs sources beyond the target module's own
    /// `@Mockable` candidates.
    let usesDependencySources: Bool
    private var protocols: [DeclarationID: [ProtocolRecord]] = [:]
    private var aliases: [DeclarationID: [AliasRecord]] = [:]
    /// By the name of the alias.
    private var extensionAliases: [String: [ExtensionAlias]] = [:]
    private var declaredTypes: [DeclarationID: [DeclaredType]] = [:]
    /// Sources not parsed as candidates, by module, read when resolution first
    /// consults the module and parsed on demand. The modules read are the only
    /// dependencies whose sources can affect the generated mocks.
    private var remainingSources: [String: [SourceInput]] = [:]
    /// Unparsed sources by module and by a name they may declare.
    private var declarationIndex: [String: [String: [SourceInput]]] = [:]
    private var loadedSources = Set<SourceKey>()
    private var exportedImports: [String: [ImportedModule]] = [:]
    private var closures: [ResolvedDeclaration: InheritanceClosure] = [:]
    private var resolving = Set<ResolvedDeclaration>()
    private var memberKeys: [SyntaxIdentifier: String] = [:]
    private var canonicalTypes: [SyntaxIdentifier: CanonicalTypes] = [:]
    private var aliasDefinitions: [SyntaxIdentifier: AliasDefinition] = [:]
    private var resolvingAliases = Set<SyntaxIdentifier>()
    /// Keeps rewritten declarations alive, because syntax identifiers are only
    /// unique among existing nodes.
    private var qualifiedDeclarations: [ProtocolDeclSyntax] = []
    private var typeNames: [DeclarationID: TypeNames] = [:]
    /// Names of types that a module declares inside `#if`.
    private var conditionalTypes = Set<DeclarationID>()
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

    /// The `@_exported` imports of `module`, which its own files and its
    /// importers see alike.
    private func exportedImports(of module: String) throws -> [ImportedModule] {
        if let imports = exportedImports[module] {
            return imports
        }
        try load(remainingSources(of: module).filter { containsText("@_exported", in: $0.source) })
        let imports = units.filter { $0.module == module }.flatMap(\.importedModules).filter(\.isExported)
        exportedImports[module] = imports
        return imports
    }

    private func declarations(named name: String, in module: String, visibleTo unit: Int?, from visibility: DeclarationVisibility) throws -> [DeclaredType] {
        try loadDeclarations(named: name, in: module)
        return (declaredTypes[DeclarationID(module: module, name: name)] ?? []).filter { $0.visibility >= visibility || $0.unit == unit }
    }

    /// What an unqualified name means in a file: a declaration of its module, or
    /// else of its imports. More than one result is ambiguous.
    private func lookUp(_ name: String, from unit: Int) throws -> [DeclaredType] {
        try lookUp(name, in: units[unit].module, unit: unit, imports: units[unit].importedModules)
    }

    private func lookUp(_ name: String, in scope: GeneratedScope) throws -> [DeclaredType] {
        try lookUp(name, in: targetModule, unit: nil, imports: scope.imports)
    }

    private func lookUp(_ name: String, in module: String, unit: Int?, imports: [ImportedModule]) throws -> [DeclaredType] {
        let own = try declarations(named: name, in: module, visibleTo: unit, from: .module)
        guard own.isEmpty else {
            return own
        }
        let imports = try imports + exportedImports(of: module)
        let scoped = try lookUp(name, through: imports.filter { $0.declaration == name })
        return try scoped.isEmpty ? lookUp(name, through: imports.filter { $0.declaration == nil }) : scoped
    }

    private func lookUp(_ name: String, through imports: [ImportedModule]) throws -> [DeclaredType] {
        var visited = Set<String>()
        var found = Set<DeclaredType>()
        for imported in imports {
            // Only the module named by a testable import shows its internal declarations.
            try found.formUnion(lookUp(name, in: imported.module, from: imported.isTestable ? .module : .package, visited: &visited))
        }
        // The generator does not know which modules share a package. If a package
        // declaration were visible, Swift would reject the ambiguous source itself.
        let unrestricted = found.filter { $0.visibility != .package }
        return (unrestricted.count == 1 ? unrestricted : found).sorted { $0.id.description < $1.id.description }
    }

    /// What a name means in a module seen from outside: its own declaration, or
    /// else one that it re-exports.
    private func lookUp(
        _ name: String,
        in module: String,
        from visibility: DeclarationVisibility,
        visited: inout Set<String>
    ) throws -> [DeclaredType] {
        guard availableSourceModules.contains(module) else {
            return []
        }
        let own = try declarations(named: name, in: module, visibleTo: nil, from: visibility)
        guard own.isEmpty, visited.insert(module).inserted else {
            return own
        }
        var found: [DeclaredType] = []
        for exported in try exportedImports(of: module) where exported.declaration == nil || exported.declaration == name {
            found += try lookUp(name, in: exported.module, from: .package, visited: &visited)
        }
        return found
    }

    private func register(_ parsed: [SourceUnit]) {
        for unit in parsed {
            let unitIndex = units.count
            units.append(unit)
            loadedSources.insert(SourceKey(module: unit.module, path: unit.path))
            for item in unit.tree.statements {
                if let declared = DeclaredType(item, module: unit.module, unit: unitIndex) {
                    declaredTypes[declared.id, default: []].append(declared)
                } else if let conditional = item.item.as(IfConfigDeclSyntax.self) {
                    conditionalTypes.formUnion(declaredTypeNames(in: conditional).map { .init(module: unit.module, name: $0) })
                }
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
                } else if let declaration = item.item.as(ExtensionDeclSyntax.self) {
                    for alias in declaration.memberBlock.members.compactMap({ $0.decl.as(TypeAliasDeclSyntax.self) }) {
                        extensionAliases[plainName(alias.name.text), default: []]
                            .append(.init(extendedType: declaration.extendedType, declaration: alias, unit: unitIndex))
                    }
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

        try validateMacroMarkers()
        var preparedMocks: [String: [PreparedMock]] = [:]
        var contributingUnits: [String: Set<Int>] = [:]
        var exposedRecords: [String: [ProtocolRecord]] = [:]
        var publicPaths = Set<String>()
        for root in roots {
            try loadDeclarations(named: root.id.name, in: root.id.module)
            if protocols[root.id]?.count != 1 {
                throw sourceError(at: root, "ambiguous top-level protocol '\(root.id.name)' in module '\(root.id.module)'")
            }
            let access = try AccessLevel.read(from: root, units: units)
            let closure = try inheritanceClosure(of: root)
            if access != .internal {
                exposedRecords[units[root.unit].path, default: []] += closure.protocols
            }
            if access == .public {
                publicPaths.insert(units[root.unit].path)
            }
            contributingUnits[units[root.unit].path, default: []].formUnion(closure.protocols.map(\.unit) + closure.aliases.map(\.unit))
        }
        let scopes = contributingUnits.reduce(into: [String: GeneratedScope]()) { scopes, contribution in
            scopes[contribution.key] = generatedScope(of: contribution.value)
        }
        for root in roots {
            let path = units[root.unit].path
            guard let scope = scopes[path] else {
                continue
            }
            let access = try AccessLevel.read(from: root, units: units)
            try preparedMocks[path, default: []].append(prepareMock(root: root, access: access, flattened: flatten(root, in: scope)))
        }

        var files: [String: GeneratedFile] = [:]
        for (path, mocks) in preparedMocks {
            let input = try FileGenerationInput(
                mocks: mocks.map(\.input),
                imports: imports(
                    of: contributingUnits[path] ?? [],
                    exposing: exposedRecords[path] ?? [],
                    mockAccess: publicPaths.contains(path) ? .public : exposedRecords[path] == nil ? .internal : .package
                )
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

    /// The compiler macro sees only names, so it takes any protocol named like a
    /// marker for the marker.
    private func validateMacroMarkers() throws {
        for record in protocols.values.flatMap(\.self).sorted(by: { $0.id.name < $1.id.name })
            where record.id.module == targetModule && hasAttribute(named: "Mockable", in: record.declaration.attributes)
            && !hasCustomInheritance(record.declaration) && !requestsBuildPlugin(record.declaration) {
            for inherited in inheritedTypes(of: record.declaration) {
                for reference in try references(in: inherited, unit: record.unit, inheritedBy: record.id.name) {
                    guard case let .protocolDecl(parent) = try resolve(reference, from: record.unit, inheritedBy: record.id.name) else {
                        continue
                    }
                    throw sourceError(
                        at: record,
                        "@Mockable(.macro) mistakes '\(parent.id)', inherited by '\(record.id.name)', for Swift's '\(reference.name)'; use @Mockable(.buildPlugin)"
                    )
                }
            }
        }
    }

    /// The import statements mocks need for declarations from these units, when
    /// public or package mocks declare the requirements of `exposedRecords`.
    private func imports(
        of contributingUnits: Set<Int>,
        exposing exposedRecords: [ProtocolRecord],
        mockAccess: AccessLevel
    ) throws -> [String] {
        var exposedTypes: ExposedTypes?
        var imports = GeneratedImports(mockAccess: mockAccess, restrictedModules: restrictedModules) { module in
            let types = try exposedTypes ?? self.exposedTypes(of: exposedRecords)
            exposedTypes = types
            return module == "Mocksmith" || types.includesUnknown || types.includesImported && self.availableSourceModules.contains(module)
        }
        for unit in contributingUnits.map({ units[$0] }) {
            if unit.module != targetModule {
                imports.insert(module: unit.module)
            }
            imports.insert(importStatements(in: unit.imports, excluding: targetModule), fromTarget: unit.module == targetModule)
        }
        return try imports.statements()
    }

    /// Where the types come from that the requirements of these protocols mention.
    private func exposedTypes(of records: [ProtocolRecord]) throws -> ExposedTypes {
        var types = ExposedTypes()
        var visitedAliases = Set<SyntaxIdentifier>()
        func visit(_ names: TypeNames, from unit: Int, owner: ProtocolRecord?) throws {
            let members = try owner.map { try memberTypes(of: $0, naming: names) } ?? [:]
            for module in names.qualified.filter(\.isSelector).map(\.base) {
                let isReadable = availableSourceModules.contains(module)
                types.includesImported = types.includesImported || isReadable
                types.includesUnknown = types.includesUnknown || !isReadable && !swiftTypeNames.contains(module)
            }
            for name in names.unqualified.union(names.membersOfSelf) {
                switch members[name] {
                    case .associatedType:
                        continue
                    case let .alias(alias, unit, owner):
                        // An alias exposes the types that it stands for.
                        if visitedAliases.insert(alias.id).inserted {
                            try visit(TypeNames(in: alias), from: unit, owner: owner)
                        }
                    case nil:
                        let declared = try lookUp(name, from: unit)
                        let isModule = availableSourceModules.contains(name) && names.qualified.contains { $0.base == name }
                        types.includesImported = types.includesImported || isModule || declared.contains { $0.id.module != targetModule }
                        types.includesUnknown = types.includesUnknown || declared.isEmpty && !isModule && !swiftTypeNames.contains(name)
                        for alias in declared.flatMap({ aliases[$0.id] ?? [] }) where visitedAliases.insert(alias.declaration.id).inserted {
                            try visit(TypeNames(in: alias.declaration), from: alias.unit, owner: nil)
                        }
                }
            }
        }
        for record in records {
            try visit(TypeNames(in: record.declaration), from: record.unit, owner: record)
        }
        return types
    }

    /// The modules that any file of the target imports with less than public access.
    private lazy var restrictedModules: Set<String> = {
        let sources = target.contents.filter { input in restrictedImportTexts.contains { containsText($0, in: input.source) } }
        let paths = Set(sources.map(\.path))
        let loaded = units.filter { $0.module == targetModule && paths.contains($0.path) }
        let missing = sources.filter { !loadedSources.contains(SourceKey(module: $0.module, path: $0.path)) }
        return Set((loaded + Self.parse(missing)).flatMap { MocksmithGeneratorCore.restrictedModules(in: $0.imports) })
    }()

    private func generatedScope(of indices: Set<Int>) -> GeneratedScope {
        let contributing = indices.map { units[$0] }
        let ownModules = Set(contributing.map(\.module)).subtracting([targetModule]).sorted()
        let importSets = Set(contributing.map { Set($0.importedModules) })
        return GeneratedScope(
            imports: ownModules.map(ImportedModule.init(module:)) + importSets.flatMap(\.self),
            isUniform: ownModules.isEmpty && importSets.count == 1
        )
    }

    /// The associated types and type aliases that a protocol declares or inherits.
    private func memberTypes(of record: ProtocolRecord) throws -> [String: MemberType] {
        try inheritanceClosure(of: record).protocols.reduce(into: [:]) { types, record in
            for member in record.declaration.memberBlock.members {
                if let associatedType = member.decl.as(AssociatedTypeDeclSyntax.self) {
                    types[plainName(associatedType.name.text)] = .associatedType(record.id)
                } else if let alias = member.decl.as(TypeAliasDeclSyntax.self) {
                    let name = plainName(alias.name.text)
                    if case .associatedType = types[name] {
                        continue
                    }
                    types[name] = .alias(alias, unit: record.unit, owner: record)
                }
            }
        }
    }

    /// The same for the names that a declaration uses, which can also be aliases
    /// in extensions of these protocols.
    private func memberTypes(of record: ProtocolRecord, naming names: TypeNames) throws -> [String: MemberType] {
        var types = try memberTypes(of: record)
        for name in names.unqualified.union(names.membersOfSelf) where types[name] == nil {
            types[name] = try extensionAlias(named: name, of: record)
        }
        return types
    }

    private func extensionAlias(named name: String, of record: ProtocolRecord) throws -> MemberType? {
        let protocols = try inheritanceClosure(of: record).protocols
        var modules = Set(protocols.map(\.id.module))
        for module in modules {
            try loadDeclarations(named: name, in: module)
        }
        // A name without another declaration was looked up in every import.
        if try lookUp(name, from: record.unit).isEmpty {
            modules.formUnion(units[record.unit].importedModules.map(\.module))
        }
        for alias in extensionAliases[name] ?? [] where modules.contains(units[alias.unit].module) {
            let extended = try declaredTypes(namedBy: alias.extendedType, from: alias.unit).map(\.id)
            if let owner = protocols.first(where: { extended.contains($0.id) }) {
                return .alias(alias.declaration, unit: alias.unit, owner: owner)
            }
        }
        return nil
    }

    private func declaredTypes(namedBy type: TypeSyntax, from unit: Int) throws -> [DeclaredType] {
        if let identifier = type.as(IdentifierTypeSyntax.self) {
            return try lookUp(plainName(identifier.name.text), from: unit)
        }
        guard let member = type.as(MemberTypeSyntax.self), let module = member.baseType.as(IdentifierTypeSyntax.self) else {
            return []
        }
        var visited = Set<String>()
        return try lookUp(plainName(member.name.text), in: plainName(module.name.text), from: .module, visited: &visited)
    }

    /// The declaration of `record` with the types it names spelled so that they
    /// mean the same in the mock of `root` as in the file that declares them.
    private func declaration(of record: ProtocolRecord, in scope: GeneratedScope, mocking root: ProtocolRecord) throws -> ProtocolDeclSyntax {
        let names = typeNames[record.id] ?? TypeNames(in: record.declaration)
        typeNames[record.id] = names
        let ownMemberTypes = try memberTypes(of: record, naming: names)
        let mockMemberTypes = try memberTypes(of: root)
        var bases: [String: TypeNameBase] = [:]
        var hiddenModules = Set<String>()
        for name in names.unqualified.sorted() {
            if ownMemberTypes[name] == nil, names.qualified.contains(where: { $0.base == name && !$0.isSelector }), try isModule(name, in: record.unit) {
                if try mockMemberTypes[name] != nil || isDeclared(name, in: scope) {
                    hiddenModules.insert(name)
                }
                continue
            }
            switch (ownMemberTypes[name], mockMemberTypes[name]) {
                case (.alias, _):
                    // In a class, a type of its scope hides the alias of a protocol it conforms to.
                    bases[name] = try lookUp(name, in: scope).isEmpty ? nil : .protocolType
                case (.associatedType, _):
                    continue
                case let (nil, .associatedType(owner)):
                    bases[name] = try requiredModule(for: name, of: record, in: scope, mocking: root, hiddenBy: owner).map(TypeNameBase.module)
                case (nil, _):
                    guard !scope.isUniform else {
                        continue
                    }
                    let module = try requiredModule(for: name, of: record, in: scope, mocking: root, hiddenBy: nil)
                        ?? unambiguousModule(for: name, of: record, in: scope)
                    bases[name] = module.map(TypeNameBase.module)
            }
        }
        guard !bases.isEmpty || !hiddenModules.isEmpty else {
            return record.declaration
        }
        let qualified = TypeQualifier(bases: bases, modules: hiddenModules).qualify(record.declaration)
        qualifiedDeclarations.append(qualified)
        return qualified
    }

    /// Whether a name before a dot is a module in a file, which a type with the name would hide.
    private func isModule(_ name: String, in unit: Int) throws -> Bool {
        try (availableSourceModules.contains(name) || units[unit].importedModules.contains { $0.module == name }) && lookUp(name, from: unit).isEmpty
    }

    /// Whether a name is, or could be, a type in the generated file.
    private func isDeclared(_ name: String, in scope: GeneratedScope) throws -> Bool {
        try !lookUp(name, in: scope).isEmpty || conditionalTypes.contains(.init(module: targetModule, name: name))
    }

    /// The module to write before a type name, or nil when the name already
    /// means the same in the generated file.
    private func requiredModule(
        for name: String,
        of record: ProtocolRecord,
        in scope: GeneratedScope,
        mocking root: ProtocolRecord,
        hiddenBy memberType: DeclarationID?
    ) throws -> String? {
        let module = units[record.unit].module
        let declared = try lookUp(name, from: record.unit)
        let generated = try lookUp(name, in: scope)
        let isHiddenConditionally = module != targetModule && conditionalTypes.contains(.init(module: targetModule, name: name))
        guard memberType != nil || declared != generated || isHiddenConditionally && !declared.isEmpty else {
            return nil
        }
        let conflict = memberType.map { "\($0.name).\(name)" } ?? generated.first?.id.description ?? "\(targetModule).\(name)"
        let type = record.id == root.id ? "type '\(name)'" : "type '\(name)' of inherited protocol '\(record.id.name)'"
        if let declaration = declared.first {
            // An ambiguous name is an error in the source, which the compiler reports.
            return declared.count == 1 ? declaration.id.module : nil
        }
        if conditionalTypes.contains(.init(module: module, name: name)) {
            return nil
        }
        guard try modulesWithoutSource(declaring: name, for: module, units[record.unit].importedModules).isEmpty else {
            throw sourceError(
                at: root,
                "cannot mock '\(root.id.name)': \(type) comes from a module without readable source and has the same name as '\(conflict)'; "
                    + "write it with its module name in '\(record.id.name)', or rename '\(conflict)'"
            )
        }
        return "Swift"
    }

    /// The module to write before a type name that could also come from an import
    /// that only the generated file has.
    private func unambiguousModule(for name: String, of record: ProtocolRecord, in scope: GeneratedScope) throws -> String? {
        let unit = units[record.unit]
        let declared = try lookUp(name, from: record.unit)
        guard declared.count == 1, let module = declared.first?.id.module, module != targetModule else {
            return nil
        }
        var competing = try modulesWithoutSource(declaring: name, for: targetModule, scope.imports)
        if module != unit.module {
            // The source compiles, so its own imports do not declare the name.
            try competing.subtract(modulesWithoutSource(declaring: name, for: unit.module, unit.importedModules))
        }
        return competing.isEmpty ? nil : module
    }

    /// The imported modules without readable source that could declare a type.
    private func modulesWithoutSource(declaring name: String, for module: String, _ imports: [ImportedModule]) throws -> Set<String> {
        var pending = try imports + exportedImports(of: module)
        var visited = Set<String>()
        var unreadable = Set<String>()
        while let imported = pending.popLast() {
            guard imported.module != "Mocksmith", imported.declaration == nil || imported.declaration == name,
                  visited.insert(imported.module).inserted else {
                continue
            }
            if availableSourceModules.contains(imported.module) {
                pending += try exportedImports(of: imported.module)
            } else {
                unreadable.insert(imported.module)
            }
        }
        return unreadable
    }

    /// Resolves the type names of a declaration, so that requirements of several
    /// files are the same only when their types are.
    private func canonicalTypes(for declaration: ProtocolDeclSyntax, of record: ProtocolRecord) throws -> CanonicalTypes {
        if let types = canonicalTypes[declaration.id] {
            return types
        }
        let names = TypeNames(in: declaration)
        let types = try canonicalTypes(for: names, from: record.unit, members: memberTypes(of: record, naming: names))
        canonicalTypes[declaration.id] = types
        return types
    }

    private func canonicalTypes(for names: TypeNames, from unit: Int, members: [String: MemberType]) throws -> CanonicalTypes {
        var types = CanonicalTypes()
        func resolve(_ path: String, _ declared: [DeclaredType], unresolved: String?) throws {
            guard declared.count == 1, let declaration = declared.first else {
                types.declarations[path] = declared.isEmpty ? unresolved : nil
                return
            }
            types.declarations[path] = declaration.id.description
            if declaration.kind == .alias, let alias = aliases[declaration.id]?.first(where: { $0.unit == declaration.unit }) {
                types.aliases[path] = try definition(of: alias.declaration, unit: alias.unit, owner: nil)
            }
        }
        for name in names.unqualified.union(names.membersOfSelf) {
            switch members[name] {
                case .associatedType: continue
                case let .alias(alias, unit, owner): types.aliases[name] = try definition(of: alias, unit: unit, owner: owner)
                case nil: try resolve(name, lookUp(name, from: unit), unresolved: nil)
            }
        }
        let importedModules = Set(units[unit].importedModules.map(\.module))
        for qualified in names.qualified {
            let isReadable = availableSourceModules.contains(qualified.base)
            if !qualified.isSelector {
                guard isReadable || importedModules.contains(qualified.base), members[qualified.base] == nil,
                      try lookUp(qualified.base, from: unit).isEmpty else {
                    continue
                }
            }
            var visited = Set<String>()
            let declared = try lookUp(qualified.name, in: qualified.base, from: .module, visited: &visited)
            // An unqualified name that no readable source declares is left as it is.
            try resolve(qualified.path, declared, unresolved: isReadable ? nil : qualified.name)
        }
        return types
    }

    /// Returns nil for an alias that depends on itself, which the compiler reports.
    private func definition(of alias: TypeAliasDeclSyntax, unit: Int, owner: ProtocolRecord?) throws -> AliasDefinition? {
        if let definition = aliasDefinitions[alias.id] {
            return definition
        }
        guard resolvingAliases.insert(alias.id).inserted else {
            return nil
        }
        defer { resolvingAliases.remove(alias.id) }
        let names = TypeNames(in: alias)
        let members = try owner.map { try memberTypes(of: $0, naming: names) } ?? [:]
        let definition = try AliasDefinition(
            parameters: alias.genericParameterClause?.parameters.map { plainName($0.name.text) } ?? [],
            value: alias.initializer.value,
            types: canonicalTypes(for: names, from: unit, members: members),
            associatedTypes: associatedTypeNames(in: members)
        )
        aliasDefinitions[alias.id] = definition
        return definition
    }

    /// Reports what would otherwise be blamed on the protocol that inherits `record`.
    private func validateReadability(of record: ProtocolRecord, inheritedBy root: ProtocolRecord) throws {
        let problem: String
        let node: Syntax
        if record.declaration.hasError {
            problem = "has a syntax error"
            node = firstError(in: Syntax(record.declaration))
        } else if let conditional = record.declaration.memberBlock.members.first(where: { $0.decl.is(IfConfigDeclSyntax.self) }) {
            problem = "has requirements inside #if, which are not supported"
            node = Syntax(conditional)
        } else {
            return
        }
        throw sourceError(
            at: root,
            "cannot mock '\(root.id.name)': inherited protocol '\(record.id.name)' \(problem) (\(shortLocation(of: node, in: units[record.unit])))"
        )
    }

    private func firstError(in node: Syntax) -> Syntax {
        node.children(viewMode: .all).first(where: \.hasError).map(firstError) ?? node
    }

    /// The protocols that a mock conforms to, and what they make of each other's
    /// associated types.
    private func contributions(
        to root: ProtocolRecord,
        in scope: GeneratedScope
    ) throws -> (protocols: [ContributingProtocol], bindings: AssociatedTypeBindings) {
        let records = try inheritanceClosure(of: root).protocols
        for record in records where record.id != root.id {
            try validateReadability(of: record, inheritedBy: root)
        }
        let protocols = try records.map { record in
            let declaration = try declaration(of: record, in: scope, mocking: root)
            return try ContributingProtocol(
                record: record,
                declaration: declaration,
                // Requirements of a single protocol are never restated.
                types: records.count == 1 ? CanonicalTypes() : canonicalTypes(for: declaration, of: record),
                ancestors: Set(inheritanceClosure(of: record).protocols.map(\.id))
            )
        }
        var bindings = try AssociatedTypeBindings(names: records.count > 1 ? associatedTypeNames(in: memberTypes(of: root)) : [])
        if let conflict = bindings.bind(protocols) {
            throw sourceError(
                at: root,
                "cannot mock '\(root.id.name)': property '\(conflict.inherited.name)' is declared as "
                    + "'\(conflict.inherited.text)' and as '\(conflict.redeclared.text)'; "
                    + "fix the associated type with a requirement such as 'where \(escapedIdentifier(conflict.associatedType)) == …'"
            )
        }
        return (protocols, bindings)
    }

    private func flatten(_ root: ProtocolRecord, in scope: GeneratedScope) throws -> FlattenedProtocol {
        let closure = try inheritanceClosure(of: root)
        let (protocols, bindings) = try contributions(to: root, in: scope)

        var memberOrder: [String] = []
        var membersByKey: [String: ScopedRequirement] = [:]
        var attributes: [AttributeSyntax] = []
        var seenAttributes = Set<String>()
        var whereRequirements: [String] = []
        var seenRequirements = Set<String>()
        var nonisolatedKeys = Set<String>()
        var isolatedKeys = Set<String>()
        var mergedKeys = Set<String>()
        var isGlobalActorIsolated = closure.isGlobalActorIsolated
        var rootDeclaration = root.declaration

        for contributing in protocols {
            let (record, declaration) = (contributing.record, contributing.declaration)
            if record.id == root.id {
                rootDeclaration = declaration
            }
            let boundTypes = bindings.isEmpty ? nil : bindings.applied(to: contributing.types)
            func key(of member: MemberBlockItemSyntax) -> String {
                boundTypes.map { memberKey(member.decl, types: $0) }
                    ?? cachedMemberKey(member, types: protocols.count == 1 ? nil : contributing.types)
            }
            let recordClosure = try inheritanceClosure(of: record)
            isGlobalActorIsolated = isGlobalActorIsolated || recordClosure.isGlobalActorIsolated
            let isIsolated = recordClosure.isGlobalActorIsolated || recordClosure.markers.contains(.actor)
            let recordMembers: [MemberBlockItemSyntax] = declaration.memberBlock.members.filter { !bindings.isBinding($0.decl) }
            let synchronousKeys = Set(recordMembers.filter { !isAsyncFunction($0.decl) }.map(key))
            for member in recordMembers {
                var key = key(of: member)
                // One protocol cannot restate its own requirement, so this is an overload.
                if isAsyncFunction(member.decl), synchronousKeys.contains(key) {
                    key += " async"
                }
                if requiresNonisolatedWitness(member.decl, inIsolatedProtocol: isIsolated) {
                    nonisolatedKeys.insert(key)
                }
                if hasGlobalActor(member.decl) {
                    isolatedKeys.insert(key)
                }
                let requirement = ScopedRequirement(member: member, types: boundTypes ?? contributing.types)
                if let inherited = membersByKey[key] {
                    mergedKeys.insert(key)
                    membersByKey[key] = mergeRequirements(inherited, requirement)
                } else {
                    memberOrder.append(key)
                    membersByKey[key] = requirement
                }
            }
            for element in declaration.attributes {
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
            for requirement in declaration.genericWhereClause?.requirements ?? [] where typeInheritedBySelf(requirement) == nil {
                // The element's own text would include its trailing comma.
                let text = requirement.requirement.trimmedDescription
                if seenRequirements.insert(text).inserted {
                    whereRequirements.append(text)
                }
            }
        }

        let isActor = closure.markers.contains(.actor)
        let members = memberOrder.compactMap { key -> String? in
            guard let member = membersByKey[key]?.member else {
                return nil
            }
            // A witness takes the isolation of the mock or of any declaration it
            // satisfies, which only some of the inherited protocols may share.
            if nonisolatedKeys.contains(key), isActor || isGlobalActorIsolated || isolatedKeys.contains(key) {
                return memberText(nonisolatedRequirement(member.decl, inActor: isActor))
            }
            return mergedKeys.contains(key) ? memberText(member.decl) : cachedMemberText(member)
        }
        return FlattenedProtocol(
            root: rootDeclaration,
            records: protocols.map(\.record),
            aliases: closure.aliases,
            members: members,
            markers: Marker.allCases.filter(closure.markers.contains),
            attributes: attributes,
            whereRequirements: whereRequirements + bindings.inferredRequirements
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
            for reference in try references(in: inherited, unit: record.unit, inheritedBy: record.id.name) {
                try closure.append(inheritanceClosure(of: reference, from: record.unit, inheritedBy: record.id.name))
            }
        }
        closure.append(record)
        closures[node] = closure
        return closure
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
        for reference in try references(in: record.declaration.initializer.value, unit: record.unit, inheritedBy: record.id.name) {
            try closure.append(inheritanceClosure(of: reference, from: record.unit, inheritedBy: record.id.name))
        }
        closure.append(record)
        closures[node] = closure
        return closure
    }

    private func inheritanceClosure(of reference: TypeReference, from unit: Int, inheritedBy name: String) throws -> InheritanceClosure {
        switch try resolve(reference, from: unit, inheritedBy: name) {
            case let .protocolDecl(record): try inheritanceClosure(of: record)
            case let .alias(record): try inheritanceClosure(of: record)
            case let .marker(marker):
                if let message = marker.unsupportedInheritance(by: name) {
                    throw GeneratorError.source(units[unit].location(of: reference.syntax), message)
                } else {
                    InheritanceClosure(marker: marker)
                }
        }
    }

    private func cachedMemberKey(_ member: MemberBlockItemSyntax, types: CanonicalTypes?) -> String {
        guard let types else {
            return memberKey(member.decl, types: CanonicalTypes())
        }
        if let key = memberKeys[member.id] {
            return key
        }
        let key = memberKey(member.decl, types: types)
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

    private func resolve(_ reference: TypeReference, from unit: Int, inheritedBy name: String) throws -> InheritedDeclaration {
        let candidates: [DeclaredType]
        if let module = reference.module, availableSourceModules.contains(module) {
            let isTestable = units[unit].importedModules.contains { $0.module == module && $0.isTestable }
            var visited = Set<String>()
            candidates = try lookUp(
                reference.name, in: module,
                from: module == units[unit].module || isTestable ? .module : .package, visited: &visited
            )
        } else if reference.module == nil {
            candidates = try lookUp(reference.name, from: unit)
        } else {
            candidates = []
        }
        if candidates.isEmpty, let marker = Marker(rawValue: reference.name), reference.module.map(markerModules.contains) ?? true {
            return .marker(marker)
        }
        func failure(_ message: String) -> GeneratorError {
            .source(units[unit].location(of: reference.syntax), message)
        }
        guard !reference.hasGenericArguments else {
            throw failure(
                "constrained parent '\(reference.syntax.trimmedDescription)' of '\(name)' is not supported; "
                    + "inherit '\(reference.path)' and fix its associated types in a 'where' clause"
            )
        }
        if let module = reference.module, !availableSourceModules.contains(module) {
            guard try lookUp(module, from: unit).isEmpty else {
                throw nestedParentError(reference.syntax, from: unit, inheritedBy: name)
            }
            throw failure(
                "inherited protocol '\(reference.path)' of '\(name)' has no readable source available; \(unreadableModules)"
            )
        }
        guard candidates.count < 2, let candidate = candidates.first else {
            if !candidates.isEmpty {
                throw failure("ambiguous inherited name '\(reference.name)' of '\(name)': \(candidates.map(\.id.description).joined(separator: ", "))")
            }
            if let broken = brokenSource(declaring: reference.name, visibleFrom: unit) {
                throw failure("cannot resolve inherited protocol '\(reference.path)' of '\(name)' because of a syntax error in its file (\(broken))")
            }
            if let module = reference.module {
                throw failure("cannot resolve inherited name '\(module).\(reference.name)' of '\(name)'")
            }
            if reference.name == "NSObject" {
                throw superclassError(reference, from: unit, inheritedBy: name)
            }
            throw failure(
                "cannot resolve inherited protocol or composition alias '\(reference.name)' of '\(name)' in target module '\(targetModule)' or its reachable SwiftPM source dependencies; \(unreadableModules)"
            )
        }
        switch candidate.kind {
            case .protocolDecl:
                if let record = protocols[candidate.id]?.first(where: { $0.unit == candidate.unit }) {
                    return .protocolDecl(record)
                }
            case .alias:
                if let record = aliases[candidate.id]?.first(where: { $0.unit == candidate.unit }) {
                    return .alias(record)
                }
            case .classDecl:
                throw superclassError(reference, from: unit, inheritedBy: name)
            case .other:
                break
        }
        throw failure("inherited type '\(candidate.id)' of '\(name)' is not a protocol")
    }

    /// Where the parser stopped understanding a file that seems to declare a name,
    /// such as an unclosed type that takes in the rest of the file.
    private func brokenSource(declaring name: String, visibleFrom unit: Int) -> String? {
        let modules = Set(units[unit].importedModules.map(\.module)).union([units[unit].module])
        return units.first {
            modules.contains($0.module) && $0.tree.hasError && declaredNames(in: $0.tree.description)?.contains(name) == true
        }.map { shortLocation(of: firstError(in: Syntax($0.tree)), in: $0) }
    }

    private func shortLocation(of node: some SyntaxProtocol, in unit: SourceUnit) -> String {
        let location = unit.location(of: node)
        return "\(location.path.split(separator: "/").last ?? ""):\(location.line)"
    }

    private func superclassError(_ reference: TypeReference, from unit: Int, inheritedBy name: String) -> GeneratorError {
        .source(
            units[unit].location(of: reference.syntax),
            "superclass constraint '\(reference.name)' of protocol '\(name)' is not supported"
        )
    }

    private func nestedParentError(_ type: TypeSyntax, from unit: Int, inheritedBy name: String) -> GeneratorError {
        .source(
            units[unit].location(of: type),
            "inherited protocol '\(type.trimmedDescription)' of '\(name)' is nested in a type; only top-level protocols can be inherited"
        )
    }

    private func references(in type: TypeSyntax, unit: Int, inheritedBy name: String) throws -> [TypeReference] {
        if type.is(SuppressedTypeSyntax.self), let marker = Marker(type) {
            return [.init(module: nil, name: marker.rawValue, hasGenericArguments: false, syntax: type)]
        }
        if let composition = type.as(CompositionTypeSyntax.self) {
            return try composition.elements.flatMap { try references(in: $0.type, unit: unit, inheritedBy: name) }
        }
        if let identifier = type.as(IdentifierTypeSyntax.self) {
            return [
                .init(
                    module: nil,
                    name: plainName(identifier.name.text),
                    hasGenericArguments: identifier.genericArgumentClause != nil,
                    syntax: type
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
                    hasGenericArguments: member.genericArgumentClause != nil,
                    syntax: type
                )
            ]
        }
        if let member = type.as(MemberTypeSyntax.self), member.baseType.is(MemberTypeSyntax.self) {
            throw nestedParentError(type, from: unit, inheritedBy: name)
        }
        throw GeneratorError.source(
            units[unit].location(of: type),
            "unsupported inherited type syntax '\(type.trimmedDescription)' of '\(name)'"
        )
    }

    private func prepareMock(
        root: ProtocolRecord,
        access: AccessLevel,
        flattened: FlattenedProtocol
    ) throws -> PreparedMock {
        let isDirect = flattened.records.count == 1 && flattened.aliases.isEmpty
        let declaration = try isDirect ? flattened.root : resolvedProtocol(root: root, flattened: flattened)
        let input = MockGenerationInput(
            protocolSource: declaration.description,
            mockType: mockName(for: root.id.name),
            conformanceType: root.declaration.name.trimmedDescription,
            access: access == .internal ? nil : access,
            markers: flattened.markers
        )
        func generator(for declaration: ProtocolDeclSyntax) -> MockGenerator {
            MockGenerator(
                protocolDecl: declaration,
                markers: input.markers,
                mockType: input.mockType,
                conformanceType: input.conformanceType,
                access: input.access
            )
        }
        let mockGenerator = generator(for: declaration)
        // Merging the requirements hides duplicates.
        for record in flattened.records where !isDirect {
            if let duplicate = duplicatedAssociatedType(in: record.declaration) {
                throw sourceError(at: root, duplicatedAssociatedTypeMessage(duplicate) + inheritanceNote(record, inheritedBy: root))
            }
        }
        let context = BasicMacroExpansionContext(lexicalContext: [])
        // Only the nodes of the parsed declaration have locations in the source.
        let isRewritten = isDirect && declaration.id != root.declaration.id
        let valid = (isRewritten ? generator(for: root.declaration) : mockGenerator).validate(in: context)
        var warnings: [SourceDiagnostic] = []
        for diagnostic in context.diagnostics {
            // Resolved requirements may come from several files. Anchor their diagnostics
            // to the annotated root, whose source is always available to the build system.
            // A direct protocol's own requirements can be named exactly.
            let location = units[root.unit].location(of: root.declaration)
            let owner = try flattened.records.first { try $0.id != root.id && messages(for: $0).contains(diagnostic.message) }
            let message = diagnostic.message + (owner.map { inheritanceNote($0, inheritedBy: root) } ?? "")
            if diagnostic.diagMessage.severity == .error {
                throw GeneratorError.source(isDirect ? units[root.unit].location(of: diagnostic.node) : location, message)
            }
            warnings.append(SourceDiagnostic(location: location, message: message))
        }
        guard valid else {
            throw sourceError(at: root, "cannot generate mock for '\(root.id.name)'")
        }
        return PreparedMock(input: input, generator: mockGenerator, warnings: warnings)
    }

    /// The diagnostics that a protocol would have if it was mocked itself.
    private func messages(for record: ProtocolRecord) throws -> [String] {
        let context = BasicMacroExpansionContext(lexicalContext: [])
        let markers = try Array(inheritanceClosure(of: record).markers)
        _ = MockGenerator(protocolDecl: record.declaration, markers: markers).validate(in: context)
        return context.diagnostics.map(\.message)
    }

    private func inheritanceNote(_ record: ProtocolRecord, inheritedBy root: ProtocolRecord) -> String {
        record.id == root.id ? "" : "; '\(root.id.name)' inherits this from '\(record.id.name)'"
    }

    private func resolvedProtocol(
        root: ProtocolRecord,
        flattened: FlattenedProtocol
    ) throws -> ProtocolDeclSyntax {
        let attributeLines = flattened.attributes.map(\.trimmedDescription)
        let carrierName = "__MocksmithResolved_\(sanitize(targetModule))_\(sanitize(root.id.name))"
        let primary = root.declaration.primaryAssociatedTypeClause?.trimmedDescription ?? ""
        let inherited = flattened.markers.map(\.rawValue)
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
