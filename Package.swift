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
let appleOnlyCoreSources = [
    "ChatQRCode.swift", "DeviceEnrollmentChallenge.swift", "GroupChatCrypto.swift",
    "PairedChatCrypto.swift", "PilotFileLock.swift", "PinnedRosterStore.swift",
    "RelayOutbox.swift", "RosterEncryptedPilot.swift", "SignedDeviceRoster.swift",
    "TestDeviceIdentity.swift", "TinodeRelayProbe.swift"
]
let appleOnlyCoreTests = [
    "ChatQRCodeTests.swift", "GroupChatCryptoTests.swift", "PairedChatCryptoTests.swift",
    "SignedDeviceRosterTests.swift"
]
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
let appleOnlyCoreSources: [String] = []
let appleOnlyCoreTests: [String] = []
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
        .target(name: "KinlofolioCore", exclude: appleOnlyCoreSources),
        .target(name: "KinlofolioLibrary", dependencies: ["KinlofolioCore"]),
        .target(
            name: "KinlofolioCatalog",
            dependencies: catalogDependencies,
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(name: "KinlofolioCoreTests", dependencies: ["KinlofolioCore"], exclude: appleOnlyCoreTests),
        .testTarget(name: "KinlofolioLibraryTests", dependencies: ["KinlofolioLibrary"]),
        .testTarget(name: "KinlofolioCatalogTests", dependencies: ["KinlofolioCatalog", "KinlofolioLibrary"])
    ]
)
