// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BannerlordMac",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BannerlordKit", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "BannerlordApp", dependencies: ["BannerlordKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "BannerlordKitTests", dependencies: ["BannerlordKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
