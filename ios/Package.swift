// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MolterraMobileCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "MolterraMobileCore", targets: ["MolterraMobileCore"])],
    targets: [
        .target(name: "ConsumerStudy", path: "Consumer/Study"),
        .testTarget(name: "ConsumerStudyTests", dependencies: ["ConsumerStudy"], path: "ConsumerTests"),
        .target(name: "MolterraMobileCore", path: "Molterra/Core"),
        .testTarget(name: "MolterraMobileCoreTests", dependencies: ["MolterraMobileCore"], path: "Tests")
    ]
)
