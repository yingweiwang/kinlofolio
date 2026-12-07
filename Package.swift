// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Kinlofolio",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "KinlofolioCore", targets: ["KinlofolioCore"])],
    targets: [
        .target(name: "KinlofolioCore"),
        .testTarget(name: "KinlofolioCoreTests", dependencies: ["KinlofolioCore"])
    ]
)
