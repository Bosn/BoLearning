// swift-tools-version: 5.9
import PackageDescription

// BoLearnCore holds the learning method as plain Foundation code, so its tests also run on Linux.
var targets: [Target] = [
    .target(name: "BoLearnCore"),
    .testTarget(name: "BoLearnCoreTests", dependencies: ["BoLearnCore"]),
]
var products: [Product] = []
#if os(macOS)
targets += [
    // The String Catalogs are packaged by scripts/build-app.sh, not as a SwiftPM resource bundle.
    .executableTarget(name: "BoLearn", dependencies: ["BoLearnCore"], exclude: ["Catalogs"], resources: [.copy("Syntax")]),
    .testTarget(name: "BoLearnTests", dependencies: ["BoLearn", "BoLearnCore"]),
]
products.append(.executable(name: "BoLearn", targets: ["BoLearn"]))
#endif

let package = Package(name: "BoLearn", platforms: [.macOS(.v14)], products: products, targets: targets)
