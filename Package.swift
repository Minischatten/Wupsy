// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Wupsy", defaultLocalization: "en", platforms: [.macOS(.v14)],
    products: [.executable(name: "Wupsy", targets: ["Wupsy"])],
    targets: [
        .systemLibrary(name: "CArchive"),
        .target(name: "WupsyObjC"),
        // The official, unmodified package. SwiftPM rejects any other checksum. A new
        // version also needs the framework digest in scripts/verify-app.py and a review
        // of the license text and the update behavior (DISTRIBUTION.md).
        .binaryTarget(
            name: "Sparkle",
            url:
                "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
        .executableTarget(
            name: "Wupsy", dependencies: ["CArchive", "WupsyObjC", "Sparkle"],
            resources: [.process("Resources"), .copy("Manual")]),
        .testTarget(
            name: "WupsyTests", dependencies: ["Wupsy", "WupsyObjC", "Sparkle"],
            exclude: ["Fixtures"]),
    ])
