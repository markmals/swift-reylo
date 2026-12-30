// swift-tools-version: 6.4

import PackageDescription

// An external consumer of the library, written exactly as a dependent package would write it.
// `mise run test:consumer` (tools/swift-verify-consumer) tags a snapshot of the working tree with
// the version below, mirrors this URL to that local repository, and runs `swift test` here.
// Knope keeps the version below equal to the latest release; see `knope.toml`.
let package = Package(
    name: "swift-reylo-consumer",
    platforms: [.iOS(.v17), .macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/proj-theseus/swift-reylo.git", from: "0.1.0"),
        // A range, not `from:`, so Knope finds exactly one `from:` in this file: swift-reylo's.
        .package(url: "https://github.com/groue/GRDB.swift.git", "7.12.1"..<"8.0.0"),
    ],
    targets: [
        // An app's data layer: SQL in `Schema/` and `Queries/`, Swift generated from it at build
        // time, and validated domain types in front of it.
        .target(
            name: "NotesStore",
            dependencies: [
                .product(name: "Reylo", package: "swift-reylo"),
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            // The plugin reads `Queries/` itself; the app ships only the schema, for migrations.
            exclude: ["Queries"],
            resources: [.copy("Schema")],
            plugins: [.plugin(name: "ReyloPlugin", package: "swift-reylo")]
        ),
        .testTarget(name: "ConsumerTests", dependencies: ["NotesStore"]),
    ],
    swiftLanguageModes: [.v6]
)
