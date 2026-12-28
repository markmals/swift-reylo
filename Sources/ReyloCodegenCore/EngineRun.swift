internal import Foundation

/// One `reylo generate` run against the scratch schema database, with this executable as the
/// one-shot JSON-RPC generator.
struct EngineRun {
    /// The `reylo` executable from the package's artifact bundle.
    let engine: URL
    /// The scratch directory: the working directory, and home of the config and database.
    let directory: URL

    /// What the run reads instead of a project's `.reylo.yaml`, so a consumer's own Reylo setup
    /// and `.env` files never change the analysis.
    static let configuration = """
        # Written by ReyloCodegen for one run; REYLO_CONFIG names it so reylo generate reads
        # neither the project's own .reylo.yaml nor its .env files.
        env: []
        allow_untyped_params: false

        """

    /// Analyzes `queries` and has `generator` receive the request.
    ///
    /// - Throws: Reylo's diagnostics, located in the query files where Reylo locates them.
    func generate(queries: [URL], generator: [String]) throws(Diagnostics) {
        let configuration = directory.appending(path: ".reylo.yaml")
        let output = directory.appending(path: "reylo.log")
        do {
            try Data(Self.configuration.utf8).write(to: configuration)
            try Data().write(to: output)
        } catch {
            throw Diagnostics("cannot write to the scratch directory \(directory.path): \(error)")
        }

        let process = Process()
        process.executableURL = engine
        // A relative URL resolves beside REYLO_CONFIG, so no path needs escaping.
        process.arguments =
            ["generate"] + queries.map(\.path) + ["--url", "sqlite:schema.sqlite", "--"] + generator
        process.currentDirectoryURL = directory
        process.environment = ProcessInfo.processInfo.environment.merging(
            ["REYLO_CONFIG": configuration.path],
            uniquingKeysWith: { $1 }
        )
        let status: Int32
        do {
            let log = try FileHandle(forWritingTo: output)
            defer { try? log.close() }
            process.standardOutput = log
            process.standardError = log
            try process.run()
            process.waitUntilExit()
            status = process.terminationStatus
        } catch {
            throw Diagnostics("cannot run \(engine.path): \(error)")
        }
        guard status != 0 else { return }

        let log = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        let located = Self.diagnostics(in: log)
        guard located.isEmpty else { throw Diagnostics(located) }
        throw Diagnostics(
            "reylo generate exited with status \(status): "
                + log.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// The query diagnostics in Reylo's output, each with the SQL it quotes.
    ///
    /// Reylo prints each as `path:line:column: message`, followed by indented lines that quote the
    /// SQL.
    static func diagnostics(in log: String) -> [Diagnostic] {
        var diagnostics: [Diagnostic] = []
        var current: (file: String, line: Int, column: Int, lines: [String])?
        func finish() {
            if let current {
                diagnostics.append(
                    Diagnostic(
                        current.lines.joined(separator: "\n"),
                        file: current.file,
                        line: current.line,
                        column: current.column
                    )
                )
            }
            current = nil
        }
        for line in log.split(separator: "\n", omittingEmptySubsequences: false) {
            if let match = line.wholeMatch(of: /(\/.+\.sql):(\d+):(\d+): (.+)/),
                let number = Int(match.2), let column = Int(match.3)
            {
                finish()
                current = (String(match.1), number, column, [String(match.4)])
            } else if line.hasPrefix(" "), current != nil {
                current?.lines.append(String(line))
            } else {
                finish()
            }
        }
        finish()
        return diagnostics
    }
}
