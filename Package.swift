// swift-tools-version: 6.0
// ar-mac: controle do ar-condicionado LG ThinQ na barra de menus.
import PackageDescription

let package = Package(
    name: "ArMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ArMac", targets: ["ArMac"]),
        .executable(name: "armac-cli", targets: ["ArMacCLI"]),
    ],
    targets: [
        .target(name: "ArMacCore", path: "Sources/ArMacCore"),
        .executableTarget(name: "ArMac", dependencies: ["ArMacCore"], path: "Sources/ArMac"),
        .executableTarget(name: "ArMacCLI", dependencies: ["ArMacCore"], path: "Sources/ArMacCLI"),
        .testTarget(
            name: "ArMacCoreTests",
            dependencies: ["ArMacCore"],
            path: "Tests/ArMacCoreTests",
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
