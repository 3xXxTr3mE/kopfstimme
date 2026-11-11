// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KopfstimmeKit",
    defaultLocalization: "de",
    platforms: [
        .iOS(.v26),
        .macOS(.v26)
    ],
    products: [
        .library(name: "KopfstimmeKit", targets: ["KopfstimmeKit"])
    ],
    targets: [
        .target(
            name: "KopfstimmeKit",
            path: "Sources/KopfstimmeKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "KopfstimmeKitTests",
            dependencies: ["KopfstimmeKit"],
            path: "Tests/KopfstimmeKitTests"
        )
    ]
)
