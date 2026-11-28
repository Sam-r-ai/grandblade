// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GrandBladeCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GrandBladeCore", targets: ["GrandBladeCore"])
    ],
    targets: [
        .target(name: "GrandBladeCore"),
        .testTarget(name: "GrandBladeCoreTests", dependencies: ["GrandBladeCore"])
    ]
)
