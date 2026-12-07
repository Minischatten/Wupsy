// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Wupsy", defaultLocalization: "en", platforms: [.macOS(.v14)],
    products: [.executable(name: "Wupsy", targets: ["Wupsy"])],
    targets: [
        .systemLibrary(name: "CArchive"),
        .target(name: "WupsyObjC"),
        .executableTarget(
            name: "Wupsy", dependencies: ["CArchive", "WupsyObjC"],
            resources: [.process("Resources"), .copy("Manual")]),
        .testTarget(
            name: "WupsyTests", dependencies: ["Wupsy", "WupsyObjC"], exclude: ["Fixtures"]),
    ])
