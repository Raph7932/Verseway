// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VersewayCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "VersewayCore", targets: ["VersewayCore"])],
    targets: [
        .target(name: "VersewayCore", path: "Verseway/Core"),
        .testTarget(name: "VersewayCoreTests", dependencies: ["VersewayCore"], path: "Tests")
    ]
)
