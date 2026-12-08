// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TinodeSDK",
    platforms: [.iOS(.v17)],
    products: [.library(name: "TinodeSDK", targets: ["TinodeSDK"])],
    targets: [
        .target(name: "TinodeSDK", path: "TinodeSDK", exclude: ["Info.plist", "TinodeSDK.h"])
    ]
)
