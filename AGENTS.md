# swift-reylo

Use Workbench for process decisions the human leaves open. Their explicit instructions in this conversation take precedence over all Workbench guidance, including the setup steps below.

Workbench loads from `.workbench`, a gitignored link that `mise install` restores: when `.workbench` is missing or dangling, the harness loads no Workbench content and tasks that call `workbench` fail, so run `mise install`.

This file holds only what is true of this project. The process itself comes from the Workbench package.

## Purpose and layout

swift-reylo turns SQLite queries kept as `.sql` files into typed GRDB calls at build time. Its products are the `Reylo` library (the runtime generated code calls) and the `ReyloPlugin` build tool plugin (which runs Reylo's engine and the generator on the build machine). Dependents add it with SwiftPM from this repository's `v<version>` tags; there is no other distribution. `VISION.md` says what it is for, `guides/generating-queries.md` how it behaves, and `decisions/` why the engine is vendored.

| Path                                                 | What it is                                                                                                                                                                                                      |
| ---------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Package.swift`                                      | The package manifest: Swift 6 language mode, platform floors, the `Reylo` and `ReyloPlugin` products. It must stay at the repository root, because SwiftPM resolves a Git dependency only from a root manifest. |
| `Sources/Reylo/`                                     | The runtime. Every `public` declaration is API that dependents and generated code rely on.                                                                                                                      |
| `Sources/ReyloCodegenCore/`, `Sources/ReyloCodegen/` | The generator: builds the scratch schema, runs `reylo generate`, checks Reylo's preview protocol strictly, and renders Swift. Host-only; no product.                                                            |
| `Plugins/ReyloPlugin/`                               | The build tool plugin: reads a target's `reylo.json` and declares one command with its inputs and output.                                                                                                       |
| `Engine/`                                            | Reylo's release executables as the `ReyloEngine` artifact bundle, pinned by `reylo-engine.json` (decision 0001). Never edit the bundle by hand; `mise run engine` writes it.                                    |
| `Tests/ReyloFixtures/`                               | A target the plugin generates queries for (the notes SQL the server prototypes share, and a type matrix), used by `Tests/ReyloTests/`.                                                                          |
| `Tests/ReyloTests/`, `Tests/ReyloCodegenTests/`      | Swift Testing suites: the runtime against GRDB, and the generator against a request captured from Reylo 0.13.0 (`Requests/fixtures.json`).                                                                      |
| `Consumer/`                                          | A separate package that depends on the library by URL and version, exactly as a dependent would: a notes store with validated domain input. It is a verification fixture, not a product.                        |
| `tools/`                                             | Project Swift scripts. Mise puts this directory on `PATH`, so `tools/swift-<name>` runs by that name. Never call one as `swift <name>`: the Swift.org driver on Linux looks for subcommands only beside itself. |
| `.agents/skills/`                                    | Swift skills for API design, package structure, testing, concurrency, and declaration layout.                                                                                                                   |
| `knope.toml`, `CHANGELOG.md`, `.changeset/`          | Releases: Knope turns change files into the changelog, the version in `README.md` and `Consumer/Package.swift`, and the `v<version>` tag.                                                                       |

## Commands

| Command                                        | Does                                                                                                                                                                    |
| ---------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `mise run build` (`b`)                         | `swift build` for this machine, warnings as errors.                                                                                                                     |
| `mise run test` (`t`)                          | The Swift Testing suites, warnings as errors; building them runs the plugin on `Tests/ReyloFixtures`.                                                                   |
| `mise run test:consumer`                       | `swift-verify-consumer`: tags a snapshot of the working tree `v<version>`, then builds and tests `Consumer/` against it through SwiftPM with testable imports disabled. |
| `mise run test:plugin`                         | `swift-verify-plugin`: builds a scratch package through query and schema edits, broken SQL, and an iOS build, checking what regenerates and what each failure prints.   |
| `mise run engine:check`                        | `swift-package-engine --check`: verifies the committed engine bundle against its pins, offline.                                                                         |
| `mise run engine`                              | `swift-package-engine`: rebuilds the engine bundle from Reylo's GitHub release. Needs the network; run it only to change the pinned Reylo version.                      |
| `mise run build:platforms`                     | Builds the runtime for iOS, tvOS, visionOS, and watchOS devices at the declared floors.                                                                                 |
| `mise run docs`                                | Builds the DocC archive from documentation comments; a broken symbol link fails.                                                                                        |
| `mise run release:prepare`, `mise run release` | Knope's release pull request and GitHub release. CI runs them with `GITHUB_TOKEN`; never run them locally.                                                              |

`mise run check` depends on `test`, `test:consumer`, `test:plugin`, `engine:check`, `build:platforms`, and `docs`, then runs `hk check --all` (swift-format, dprint, actionlint, whitespace) and `mise run validate`. CI's `linux` job runs `test` and `test:consumer` on Linux in the official `swift:6.4.2-resolute` image, installing nothing from `mise.toml`; README's "Development" section has the Docker command that runs the same checks locally.

## Platform rules and preview

- `swift`, `swift format`, and `xcodebuild` come from the selected Xcode 27 (`xcode-select -p`) on macOS; the `linux` jobs in `ci.yml` and `release.yml` use the Swift.org toolchain of the `swift:6.4.2-resolute` image. `mise.toml` disables any Mise-managed `swift` so a Swift.org toolchain never shadows Xcode's on macOS. No platform tool is pinned in Mise.
- Swift 6 language mode with complete strict concurrency, plus the `ExistentialAny`, `InternalImportsByDefault`, and `MemberImportVisibility` upcoming features. Do not add `@preconcurrency`, `nonisolated(unsafe)`, or `@unchecked Sendable` to silence a diagnostic; fix the isolation.
- Every `public` declaration has a documentation comment that starts with a one-line summary; swift-format's `AllPublicDeclarationsHaveDocumentation` and `ValidateDocumentationComments` rules enforce it, and `mise run docs` resolves every symbol link.
- The public API is the contract: the runtime's declarations, the shape of generated code (names, `Params`, `Row`, `run` and its return types), `reylo.json`, and the type mapping. A change that removes or changes the meaning of any of them is a `major` change file. Exercise new API from `Consumer/` with plain imports; never reach for `@testable` there.
- Reylo's generator protocol and type definitions are a preview. The generator accepts only `ReyloEngine.version`, and refuses any version, field, kind, or shape it was not written for; keep it that way, and follow `guides/generating-queries.md`'s "Upgrading Reylo" to move to another release.
- GRDB owns connections, transactions, concurrency, and observation. Runtime API takes the `Database` GRDB passes to `read` and `write`; never add a connection, pool, or transaction API here.
- Validation of user input belongs to dependents' domain types (see `Consumer/`), never to generated code or the runtime; nothing here depends on OpenAPI.
- Raise a platform floor in `Package.swift` only when the library adopts an API that needs it, and say so in the change file. `mise run build:platforms` proves each floor compiles.
- The runtime supports iOS, macOS, tvOS, visionOS, watchOS, and Linux; it imports GRDB, GRDB's `GRDBSQLite`, and Foundation. The generator and plugin run on macOS (arm64, x86_64) and Linux with glibc (aarch64, x86_64), the hosts the engine bundle carries. Apple-only modules (`Darwin`, `os`, `CryptoKit`, …) need an `#if canImport(…)` guard and a Linux path in `Sources/`; `tools/swift-package-engine` is macOS-only.
- To drop a platform the library will not support, remove its proof and its claim together: for iOS, tvOS, visionOS, or watchOS, its `platforms:` entry, its `build:platforms` line, and its name in `README.md` and here; for Linux, the `linux` jobs in `ci.yml` and `release.yml` and the README's Linux sentence and Docker command. SwiftPM cannot exclude a platform, so a dependent can still try to build for a dropped one; it is simply untested and unclaimed.
- Tests run on macOS and, in CI, on Linux; iOS, tvOS, visionOS, and watchOS are build-only. A reviewer previews a change by running `mise run check` and reading the `Consumer/` tests, which show the API as a dependent sees it.
- The repository is public under the MIT License: `LICENSE` is `.agents/templates/LICENSE` with its year, and `README.md` ends with a `## License` section reading `MIT. See [LICENSE](LICENSE).` (SwiftPM has no license field.) The License job in `.github/workflows/workbench.yml` fails a pull request that changes either side. Never use another license. The `LICENSE`, `LICENSE-APACHE`, and `NOTICE.md` inside `Engine/ReyloEngine.artifactbundle/` are Reylo's own notices for the binaries it vendors, not this project's license; keep them with the binaries.
