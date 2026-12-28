import Foundation
import PackagePlugin

/// Generates a target's typed GRDB queries from its SQL at build time.
///
/// The target holds a `reylo.json` that lists its schema files and its query files. For each
/// build the plugin declares one command: `ReyloCodegen` builds the schema in a scratch SQLite
/// database inside the plugin's work directory, runs the pinned `reylo` engine over the queries,
/// and writes `ReyloQueries.swift` there for the target to compile. The command reads no
/// production database, needs no network, and never writes to the target's sources. Its declared
/// inputs are the configuration, every schema and query file, and both tools, so editing any of
/// them, or upgrading swift-reylo, regenerates the file, and nothing else does.
@main
struct ReyloPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        guard let target = target as? SourceModuleTarget else {
            throw PluginError("ReyloPlugin applies to source targets; \(target.name) is not one")
        }
        try requireDependencies(of: target)
        let configuration = try Configuration(directory: target.directoryURL)
        let engine = try context.tool(named: "reylo").url
        let generator = try context.tool(named: "ReyloCodegen").url
        let work = context.pluginWorkDirectoryURL
        let output = work.appending(path: "ReyloQueries.swift")

        let arguments =
            [
                "generate", "--engine", engine.path, "--generator", generator.path,
                "--work", work.path, "--output", output.path,
                "--access", configuration.access,
            ]
            + configuration.schema.flatMap { ["--schema", $0.path] }
            + configuration.queries.flatMap { ["--query", $0.path] }
        return [
            .buildCommand(
                displayName:
                    "Reylo: generating \(configuration.queries.count) queries for \(target.name)",
                executable: generator,
                arguments: arguments,
                inputFiles: [configuration.file, engine, generator]
                    + configuration.schema + configuration.queries,
                outputFiles: [output]
            )
        ]
    }

    /// The generated file imports `Reylo`; say so here rather than as a missing module in a file
    /// the developer never wrote. (`Reylo` brings GRDB along.)
    private func requireDependencies(of target: SourceModuleTarget) throws {
        guard target.recursiveTargetDependencies.contains(where: { $0.name == "Reylo" }) else {
            throw PluginError(
                "\(target.name) uses ReyloPlugin, so it must depend on the Reylo product of "
                    + "swift-reylo, as in .product(name: \"Reylo\", package: \"swift-reylo\")"
            )
        }
    }
}

struct PluginError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
