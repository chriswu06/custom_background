// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Underlay",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "UnderlayCore"),
        .executableTarget(name: "Underlay", dependencies: ["UnderlayCore"], exclude: ["Support/Info.plist"]),
        .testTarget(name: "UnderlayCoreTests", dependencies: ["UnderlayCore"]),
    ],
    swiftLanguageModes: [.v6]
)
