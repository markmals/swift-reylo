---
id: decision.0001
title: Vendor the Reylo engine as a SwiftPM artifact bundle
status: accepted
---

# Vendor the Reylo engine as a SwiftPM artifact bundle

## Context

`ReyloPlugin` runs `reylo generate` at build time. Reylo ships its analysis engine as a native `reylo` executable: in the npm package's per-platform optional dependencies (`@reylosql/engine-<platform>`), run through a Node launcher, and as `reylo-<platform>.tar.gz` assets of each GitHub release, with a `SHA256SUMS` file. The executable in the npm package and the one in the release asset are the same bytes (checked for darwin-arm64 0.13.0: SHA-256 `df396f6f…`).

A consumer must not need npm, Node, or a globally installed CLI, and a build may not use the network, so the plugin needs the executable from SwiftPM itself. SwiftPM delivers a host tool to a plugin as an artifact bundle in a binary target, either by URL (a zip it downloads and checks against a checksum in the manifest) or by path inside the package. Reylo publishes no artifact bundle, and this project publishes nothing yet, so there is no URL to name.

## Decision

`Engine/ReyloEngine.artifactbundle` is committed to the repository and declared as `.binaryTarget(name: "ReyloEngine", path: "Engine/ReyloEngine.artifactbundle")`. It holds Reylo's release executables byte for byte, for macOS on arm64 and x86_64 and Linux (glibc) on aarch64 and x86_64, with Reylo's `LICENSE`, `LICENSE-APACHE`, and `NOTICE.md`.

`Engine/reylo-engine.json` pins the release: each asset's URL and SHA-256 (as GitHub and `SHA256SUMS` publish them) and each extracted executable's and notice's SHA-256. `tools/swift-package-engine` rebuilds the bundle from those assets and refuses any byte that does not match a pin; `swift-package-engine --check` (in `mise run check`) verifies the committed bundle offline. `ReyloEngine.version` in the generator names the same release, and a test keeps the two equal.

Mark chose this over a macOS-only bundle and over keeping the binaries out of Git, on 2026-12-27.

## Consequences

- A dependent that adds the package by URL builds with no setup on macOS and Linux hosts; nothing reaches an app's product, because SwiftPM runs plugin tools only on the build machine.
- The repository grows by roughly 73 MB (compressed) per Reylo version, and every clone downloads every version kept in history. Upgrading Reylo rewrites the four executables.
- Upgrading Reylo means: re-reading its preview protocol and type definitions, updating the pins and `ReyloEngine.version` together, running `mise run engine`, then the full check.
- Windows and musl hosts are not packaged. Reylo publishes binaries for both; adding one is a new variant in the lock file.
- Publishing an artifact bundle zip as a release asset of this package would let the manifest name a URL and checksum instead; the lock file and tool already produce the bytes such an asset would hold.
