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
                "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628"),
        .executableTarget(
            name: "Wupsy", dependencies: ["CArchive", "WupsyObjC", "Sparkle"],
            resources: [.process("Resources"), .copy("Manual")]),
        // Runs before the first test, see Tests/WupsyTests/TestTemporaryFolder.swift.
        .target(name: "WupsyTestStart", path: "Tests/WupsyTestStart"),
        .testTarget(
            name: "WupsyTests",
            dependencies: ["Wupsy", "WupsyObjC", "WupsyTestStart", "Sparkle"],
            exclude: ["Fixtures"],
            // Swift 6.3 omits this path in the test bundle, newer versions add it. It leads
            // to the folder with Sparkle.framework beside the bundle. Test target only.
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@loader_path/../../../"])
            ]),
    ])
