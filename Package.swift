// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DustFlick",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DustFlick", targets: ["DustFlick"])
    ],
    targets: [
        .executableTarget(
            name: "DustFlick",
            path: "Sources/DustFlick",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(name: "DustFlickTests", dependencies: ["DustFlick"])
    ]
)
