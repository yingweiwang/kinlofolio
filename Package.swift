// swift-tools-version: 6.0
import PackageDescription

// BitChatNoiseExperiment links CryptoKit and stays an Apple-only experiment.
// Linux builds omit it so the portable library and catalog can be tested here.
// CSQLite is the system SQLite module on Linux; Apple platforms import SQLite3.
#if os(Linux)
let platformTargets: [Target] = [
    .systemLibrary(
        name: "CSQLite",
        path: "Sources/CSQLite",
        pkgConfig: "sqlite3",
        providers: [.apt(["libsqlite3-dev"])]
    )
]
let catalogDependencies: [Target.Dependency] = ["KinlofolioLibrary", "CSQLite"]
#else
let platformTargets: [Target] = [
    .target(name: "BitChatNoiseExperiment"),
    .testTarget(
        name: "BitChatNoiseExperimentTests",
        dependencies: ["BitChatNoiseExperiment"],
        resources: [.process("Fixtures")]
    )
]
let catalogDependencies: [Target.Dependency] = ["KinlofolioLibrary"]
#endif

let package = Package(
    name: "Kinlofolio",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KinlofolioCore", targets: ["KinlofolioCore"]),
        .library(name: "KinlofolioLibrary", targets: ["KinlofolioLibrary"]),
        .library(name: "KinlofolioCatalog", targets: ["KinlofolioCatalog"])
    ],
    targets: platformTargets + [
        .target(name: "KinlofolioCore"),
        .target(name: "KinlofolioLibrary", dependencies: ["KinlofolioCore"]),
        .target(
            name: "KinlofolioCatalog",
            dependencies: catalogDependencies,
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(name: "KinlofolioCoreTests", dependencies: ["KinlofolioCore"]),
        .testTarget(name: "KinlofolioLibraryTests", dependencies: ["KinlofolioLibrary"]),
        .testTarget(name: "KinlofolioCatalogTests", dependencies: ["KinlofolioCatalog", "KinlofolioLibrary"])
    ]
)
