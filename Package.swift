// swift-tools-version: 6.4

import PackageDescription

// Every target compiles in the Swift 6 language mode (complete strict concurrency) with these
// upcoming features, so the public API stays explicit about existentials and re-exported imports.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let grdb = Target.Dependency.product(name: "GRDB", package: "GRDB.swift")
let sqlite = Target.Dependency.product(name: "GRDBSQLite", package: "GRDB.swift")

let package = Package(
    name: "swift-reylo",
    // The deployment floors Xcode 27 recommends (each SDK's `RecommendedDeploymentTarget`). Raise
    // one only when the library adopts an API that needs it; `mise run build:platforms` proves
    // every floor still compiles. The plugin and its tools run only on the build machine.
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .tvOS(.v17),
        .visionOS(.v2),
        .watchOS(.v10),
    ],
    products: [
        // What an app links: the runtime that generated queries call.
        .library(name: "Reylo", targets: ["Reylo"]),
        // What generates those queries at build time. It runs on the build machine and adds
        // nothing to the products it builds for.
        .plugin(name: "ReyloPlugin", targets: ["ReyloPlugin"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.1")
    ],
    targets: [
        .target(name: "Reylo", dependencies: [grdb, sqlite], swiftSettings: swiftSettings),
        .target(
            name: "ReyloCodegenCore",
            dependencies: [sqlite],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "ReyloCodegen",
            dependencies: ["ReyloCodegenCore"],
            swiftSettings: swiftSettings
        ),
        // Reylo's own release binaries, unmodified; `Engine/reylo-engine.json` pins each one's
        // checksum and `swift-package-engine` rebuilds this bundle from the upstream release.
        .binaryTarget(name: "ReyloEngine", path: "Engine/ReyloEngine.artifactbundle"),
        .plugin(
            name: "ReyloPlugin",
            capability: .buildTool(),
            dependencies: ["ReyloCodegen", "ReyloEngine"]
        ),
        // Queries the plugin generates for the tests: the same plugin a dependent applies.
        .target(
            name: "ReyloFixtures",
            dependencies: ["Reylo", grdb],
            path: "Tests/ReyloFixtures",
            exclude: ["Queries"],
            resources: [.copy("Schema")],
            swiftSettings: swiftSettings,
            plugins: ["ReyloPlugin"]
        ),
        .testTarget(
            name: "ReyloTests",
            dependencies: ["Reylo", "ReyloFixtures", grdb],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ReyloCodegenTests",
            dependencies: ["ReyloCodegenCore"],
            resources: [.copy("Requests")],
            swiftSettings: swiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
