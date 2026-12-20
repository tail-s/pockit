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
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.4")
    ],
    targets: [
        .target(
            name: "PockitCore",
            path: "Sources/PockitCore"
        ),
        .executableTarget(
            name: "Pockit",
            dependencies: [
                "PockitCore",
                .product(name: "Sparkle", package: "Sparkle")
            ],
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
                .linkedFramework("UniformTypeIdentifiers"),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]
        ),
        .testTarget(
            name: "PockitCoreTests",
            dependencies: ["PockitCore"],
            path: "Tests/PockitCoreTests"
        )
    ]
)
