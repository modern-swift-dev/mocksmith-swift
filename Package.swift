// swift-tools-version: 6.4

import CompilerPluginSupport
import Foundation
import PackageDescription

#if os(macOS)
    let usePrebuiltGenerator = ProcessInfo.processInfo.environment["MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE"] != "1"
#else
    let usePrebuiltGenerator = false
#endif

let package = Package(
    name: "Mocksmith",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .tvOS(.v18),
        .watchOS(.v11)
    ],
    products: [
        .library(name: "Mocksmith", targets: ["Mocksmith"]),
        .library(name: "MocksmithCombine", targets: ["MocksmithCombine"]),
        .library(name: "MocksmithTesting", targets: ["MocksmithTesting"]),
        .library(name: "MocksmithXCTest", targets: ["MocksmithXCTest"]),
        .plugin(name: "MocksmithBuildPlugin", targets: ["MocksmithBuildPlugin"])
    ],
    dependencies: [
        .package(path: "Tests/Fixtures/external-protocols"),
        .package(
            url: "https://github.com/swiftlang/swift-docc-plugin.git",
            exact: "1.5.0"
        ),
        .package(
            url: "https://github.com/swiftlang/swift-syntax.git",
            from: "604.0.0"
        )
    ],
    targets: [
        .target(
            name: "MocksmithGeneration",
            dependencies: [
                .product(name: "SwiftDiagnostics", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax")
            ]
        ),
        .macro(
            name: "MocksmithMacros",
            dependencies: [
                "MocksmithGeneration",
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax")
            ]
        ),
        .target(name: "Mocksmith", dependencies: ["MocksmithMacros"]),
        .target(name: "MocksmithCombine", dependencies: ["Mocksmith"]),
        .target(name: "MocksmithTesting", dependencies: ["Mocksmith"]),
        .target(name: "MocksmithXCTest", dependencies: ["Mocksmith"]),
        .target(
            name: "MocksmithInheritanceFixture",
            dependencies: ["Mocksmith"],
            plugins: ["MocksmithBuildPlugin"]
        ),
        .target(
            name: "MocksmithGeneratorCore",
            dependencies: [
                "MocksmithGeneration",
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacroExpansion", package: "swift-syntax")
            ]
        ),
        .executableTarget(name: "MocksmithGenerator", dependencies: ["MocksmithGeneratorCore"]),
        .plugin(
            name: "MocksmithBuildPlugin",
            capability: .buildTool(),
            dependencies: [usePrebuiltGenerator ? "MocksmithGeneratorPrebuilt" : "MocksmithGenerator"]
        ),
        // Xcode links the testable macro object into test bundles; its renderer must also be linked.
        .testTarget(name: "MocksmithRuntimeTests", dependencies: ["Mocksmith", "MocksmithGeneration"]),
        .testTarget(
            name: "MocksmithCombineTests",
            dependencies: ["Mocksmith", "MocksmithCombine", "MocksmithGeneration"]
        ),
        .testTarget(
            name: "MocksmithMacrosTests",
            dependencies: [
                "MocksmithMacros",
                "MocksmithGeneration",
                "MocksmithGeneratorCore",
                .product(name: "SwiftSyntaxMacrosTestSupport", package: "swift-syntax")
            ]
        ),
        .testTarget(name: "MocksmithGeneratorCoreTests", dependencies: ["MocksmithGeneratorCore"]),
        .testTarget(
            name: "MocksmithIntegrationTests",
            dependencies: [
                "Mocksmith",
                "MocksmithTesting",
                "MocksmithXCTest",
                "MocksmithInheritanceFixture",
                .product(name: "ExternalProtocols", package: "external-protocols")
            ],
            swiftSettings: [.enableUpcomingFeature("MemberImportVisibility")],
            plugins: ["MocksmithBuildPlugin"]
        ),
        .testTarget(
            name: "MocksmithDefaultIsolationTests",
            dependencies: [
                "Mocksmith",
                "MocksmithTesting",
                .product(name: "ExternalProtocols", package: "external-protocols")
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)],
            plugins: ["MocksmithBuildPlugin"]
        ),
        .testTarget(
            name: "MocksmithInternalImportsTests",
            dependencies: [
                "Mocksmith",
                "MocksmithTesting",
                .product(name: "ExternalProtocols", package: "external-protocols")
            ],
            swiftSettings: [.enableUpcomingFeature("InternalImportsByDefault"), .treatAllWarnings(as: .error)],
            plugins: ["MocksmithBuildPlugin"]
        ),
        // Declares types named like those of Mocksmith and Swift, which would disturb other tests.
        .testTarget(
            name: "MocksmithNameClashTests",
            dependencies: [
                "Mocksmith",
                "MocksmithTesting",
                .product(name: "ExternalProtocols", package: "external-protocols")
            ],
            plugins: ["MocksmithBuildPlugin"]
        ),
        .testTarget(
            name: "MocksmithSamples",
            dependencies: ["Mocksmith", "MocksmithTesting", "MocksmithXCTest"],
            path: "samples/Tests",
            plugins: ["MocksmithBuildPlugin"]
        )
    ],
    swiftLanguageModes: [.v6]
)

#if os(macOS)
    // The plugin rejects conditional protocols, so its Objective-C mocks need a target of their own.
    package.targets.append(.testTarget(
        name: "MocksmithObjectiveCTests",
        dependencies: ["Mocksmith", "MocksmithTesting"],
        plugins: ["MocksmithBuildPlugin"]
    ))
#endif

if usePrebuiltGenerator {
    package.targets.append(.binaryTarget(
        name: "MocksmithGeneratorPrebuilt",
        path: "Tools/MocksmithGenerator.artifactbundle"
    ))
}
