// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Underlay",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Without its default traits it needs no other package in the app.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.99.6", traits: []),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0"),
    ],
    targets: [
        .target(name: "OwnResponsibility"),
        .target(name: "UnderlayCore", dependencies: ["OwnResponsibility"]),
        .executableTarget(name: "Underlay", dependencies: ["UnderlayCore", "SwiftTerm", .product(name: "Sparkle", package: "Sparkle")], exclude: ["Support/Info.plist", "Support/AppIcon.icns"]),
        .testTarget(name: "UnderlayCoreTests", dependencies: ["UnderlayCore", "OwnResponsibility"]),
    ],
    swiftLanguageModes: [.v6]
)
