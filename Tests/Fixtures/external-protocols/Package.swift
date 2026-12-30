// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "external-protocols",
    products: [
        .library(name: "ExternalProtocols", targets: [
            "ExternalChildProtocols",
            "ExternalHiddenProtocols",
            "ExternalPayloadTypes",
            "ExternalRecordProtocols",
            "ExternalRecordTypes",
            "ExternalReexportedProtocols",
            "ExternalVisibleProtocols"
        ])
    ],
    targets: [
        .target(name: "ExternalBaseProtocols"),
        .target(
            name: "ExternalChildProtocols",
            dependencies: ["ExternalBaseProtocols"]
        ),
        .target(name: "ExternalHiddenProtocols"),
        .target(name: "ExternalPayloadTypes"),
        .target(name: "ExternalRecordProtocols", dependencies: ["ExternalRecordTypes"]),
        .target(name: "ExternalRecordTypes"),
        .target(name: "ExternalReexportedProtocols"),
        .target(name: "ExternalVisibleProtocols")
    ],
    swiftLanguageModes: [.v6]
)
