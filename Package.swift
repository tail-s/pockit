// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pockit",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "PockitCore",
            targets: ["PockitCore"]
        ),
        .executable(
            name: "Pockit",
            targets: ["Pockit"]
        )
    ],
    targets: [
        .target(
            name: "PockitCore",
            path: "Sources/PockitCore"
        ),
        .executableTarget(
            name: "Pockit",
            dependencies: ["PockitCore"],
            path: "Sources/Pockit",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "PockitCoreTests",
            dependencies: ["PockitCore"],
            path: "Tests/PockitCoreTests"
        )
    ]
)
