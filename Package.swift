// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClaySweep",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ClaySweep", targets: ["ClaySweep"])
    ],
    targets: [
        .executableTarget(
            name: "ClaySweep",
            path: "Sources/ClaySweep",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(name: "ClaySweepTests", dependencies: ["ClaySweep"])
    ]
)
