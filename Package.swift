// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GlyphWall",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GlyphWall", targets: ["GlyphWall"]),
        .library(name: "GlyphWallCore", targets: ["GlyphWallCore"])
    ],
    targets: [
        .target(name: "GlyphWallCore"),
        .executableTarget(name: "GlyphWall", dependencies: ["GlyphWallCore"],
                          resources: [.copy("Resources/Scenes")]),
        .testTarget(name: "GlyphWallCoreTests", dependencies: ["GlyphWallCore"])
    ],
    swiftLanguageModes: [.v5]
)
