// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Navring",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Navring", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "NavringTests", dependencies: ["Navring"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
