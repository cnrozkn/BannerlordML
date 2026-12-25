// swift-tools-version: 6.0
import Foundation
import PackageDescription

let package = Package(
    name: "BannerlordML",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "BannerlordKit", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "BannerlordApp", dependencies: ["BannerlordKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "BannerlordKitTests", dependencies: ["BannerlordKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
// The interface needs Xcode 26.4. With an older one, KIT_ONLY=1 swift test still tests everything below it.
if ProcessInfo.processInfo.environment["KIT_ONLY"] != nil { package.targets.removeAll { $0.name == "BannerlordApp" } }
