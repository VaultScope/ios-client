// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "VaultScope",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "VaultScope",
            targets: ["VaultScope"]
        ),
    ],
    targets: [
        .target(
            name: "VaultScope",
            resources: [
                .process("Resources"),
            ]
        ),
    ]
)
