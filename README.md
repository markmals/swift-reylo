# swift-reylo

Typed GRDB queries generated from plain `.sql` files. A SwiftPM build tool plugin has [Reylo](https://reylo.dev) analyze each query against your own migrations, then writes Swift for it: a `Params` struct, a `Row` struct, and a throwing `run(db, params)` whose return type is `Row`, `Row?`, `[Row]`, or nothing, as Reylo inferred. The small runtime it calls checks what the analysis promised while it reads each row. [GRDB](https://github.com/groue/GRDB.swift) keeps its transactions, connections, concurrency, and observation; swift-reylo is not an ORM.

The plugin and the Reylo engine run on the build machine (macOS or Linux). Apps link only the `Reylo` runtime and GRDB, on iOS 17, macOS 14, tvOS 17, visionOS 2, and watchOS 10 or later, built with Swift 6.

## Installation

Add the package and GRDB to a `Package.swift` manifest:

```swift
dependencies: [
    .package(url: "https://github.com/proj-theseus/swift-reylo.git", from: "0.1.0"),
    .package(url: "https://github.com/groue/GRDB.swift.git", "7.12.1"..<"8.0.0"),
],
```

Then give the target that holds your SQL both runtime products and the plugin:

```swift
.target(
    name: "NotesStore",
    dependencies: [
        .product(name: "Reylo", package: "swift-reylo"),
        .product(name: "GRDB", package: "GRDB.swift"),
    ],
    exclude: ["Queries"],
    resources: [.copy("Schema")],
    plugins: [.plugin(name: "ReyloPlugin", package: "swift-reylo")]
)
```

The version above is the latest release; Knope updates it with each one. No npm, Node, or Reylo CLI is needed: the package carries Reylo's own release binaries as a checksum-pinned artifact bundle.

## Usage

Next to the target's sources, `reylo.json` names the SQL that builds the schema and the queries, relative to the target's directory:

```json
{
    "schema": ["Schema"],
    "queries": ["Queries"],
    "access": "internal"
}
```

```
Sources/NotesStore/
    reylo.json
    Schema/0001_notes.sql     -- CREATE TABLE notes (id text PRIMARY KEY, owner_id text NOT NULL, …)
    Queries/get_note.sql      -- SELECT id, title, body, created_at, updated_at FROM notes
                              -- WHERE owner_id = :owner_id AND id = :id;
```

Each build that changes one of those files regenerates `GetNote` and its siblings:

```swift
import GRDB

let note: GetNote.Row? = try dbQueue.read { db in
    try GetNote.run(db, .init(ownerId: "alice", id: "n1"))
}
```

Validation of user input stays in your own domain types, which hand validated values to the generated parameters:

```swift
extension CreateNote.Params {
    init(_ draft: NoteDraft, id: String, ownerId: String, now: Int64) {
        self.init(id: id, ownerId: ownerId, title: draft.title, body: draft.body, now: now)
    }
}
```

[The guide](guides/generating-queries.md) covers `reylo.json`, how SQLite types map to Swift, the errors the build and the runtime report, and the limits. `Consumer/` is a complete example. `mise run docs` builds the runtime's API reference as a DocC archive.

## Development

Requirements: macOS with Xcode 27 selected (`xcode-select -p`) and its iOS, tvOS, visionOS, and watchOS platform support installed, plus [mise](https://mise.jdx.dev), which installs everything else from `mise.toml` and `mise.lock`.

```sh
mise trust && mise install
mise run setup     # resolve packages, Beads, git hooks
mise run check     # the blocking gate CI runs
```

| Command                    | Does                                                                                                  |
| -------------------------- | ----------------------------------------------------------------------------------------------------- |
| `mise run test` (`t`)      | The Swift Testing suites: the runtime against GRDB, the generator, and plugin-generated fixtures.     |
| `mise run test:consumer`   | Builds and tests `Consumer/`, a separate package that depends on this one through a version tag.      |
| `mise run test:plugin`     | Builds a scratch package through edits: regeneration, no-op rebuilds, located errors, an iOS build.   |
| `mise run engine:check`    | Verifies the committed Reylo engine against the checksums in `Engine/reylo-engine.json`, offline.     |
| `mise run engine`          | Rebuilds `Engine/ReyloEngine.artifactbundle` from Reylo's GitHub release (downloads; network needed). |
| `mise run build:platforms` | Builds the runtime for iOS, tvOS, visionOS, and watchOS at their deployment floors.                   |
| `mise run docs`            | Builds the DocC archive; a broken symbol link fails.                                                  |
| `mise run fmt` (`f`)       | Formats Swift, Markdown, JSON, YAML, and TOML in place.                                               |
| `mise run check` (`c`)     | All of the above but `engine`, plus lint and record validation.                                       |

`mise tasks` lists the rest.

CI's `linux` job runs `mise run test` and `mise run test:consumer` in the official `swift:6.4.2-resolute` image. To run the same checks on Linux locally, use Docker (Colima shares only your home directory by default) from the repository root:

```sh
docker run --rm --volume "$PWD:/package" --workdir /package swift:6.4.2-resolute sh -ec '
    apt-get update -q && apt-get install -yq libsqlite3-dev
    git config --global --add safe.directory /package
    swift test --scratch-path .build/linux -Xswiftc -warnings-as-errors
    PATH="$PWD/tools:$PATH" swift-verify-consumer'
```

## Layout

| Path                                                 | What it is                                                                                                   |
| ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| `Package.swift`                                      | The manifest. It stays at the repository root so SwiftPM can resolve this repository as a dependency.        |
| `Sources/Reylo/`                                     | The runtime that generated code calls: `ReyloQuery`, `ReyloRow`, `ReyloError`.                               |
| `Sources/ReyloCodegenCore/`, `Sources/ReyloCodegen/` | The generator: reads Reylo's JSON-RPC request, checks it, and writes Swift.                                  |
| `Plugins/ReyloPlugin/`                               | The build tool plugin: reads `reylo.json` and declares the generator's inputs and output.                    |
| `Engine/`                                            | Reylo's release binaries as a SwiftPM artifact bundle, and the lock file that pins them.                     |
| `Tests/`                                             | Swift Testing suites, and `ReyloFixtures`, a target the plugin generates queries for.                        |
| `Consumer/`                                          | An external consumer: a notes store with validated domain input, used to verify releases.                    |
| `tools/`                                             | Project Swift scripts, run by name (`swift-verify-consumer`, `swift-verify-plugin`, `swift-package-engine`). |
| `proposals/`, `decisions/`, `policies/`, `guides/`   | The written record of intent and its consequences.                                                           |

## Releasing

Every pull request carries a change file (`workbench change-files create`) or a `Release-Note: none` trailer. On `main`, Knope keeps a release pull request open with the next version and changelog entry. Merging it runs `mise run check` and the Linux tests on the merged commit, then publishes a GitHub release and tags `v<version>`, which is what SwiftPM resolves. See `CHANGELOG.md` for released versions.

The first release is 0.1.0, whatever its change files say: until a release reaches the repository variable `RELEASE_VERSION` (0.1.0 when unset), the Prepare release workflow uses that variable as the next version. Set it to `1.0.0` to declare a stable release.

## License

MIT. See [LICENSE](LICENSE).

The Reylo engine in `Engine/ReyloEngine.artifactbundle/` is Reylo's own release, redistributed unmodified under its own notices: the `LICENSE`, `LICENSE-APACHE`, and `NOTICE.md` beside the binaries.
