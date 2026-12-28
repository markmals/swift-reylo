public import Foundation

/// What one generation reads and writes. `ReyloPlugin` fills it in for each target.
public struct GenerateOptions: Sendable {
    /// The `reylo` executable.
    public var engine: URL
    /// This generator's executable, which `reylo generate` runs to deliver its request.
    public var generator: URL
    /// A directory the build owns, for the scratch database and Reylo's request.
    public var workDirectory: URL
    /// The Swift file to write.
    public var output: URL
    /// The access level of the generated declarations.
    public var access: AccessLevel
    /// The SQL files that build the schema, in the order to run them.
    public var schema: [URL]
    /// The query files, one statement each.
    public var queries: [URL]

    /// Creates options for one generation.
    public init(
        engine: URL,
        generator: URL,
        workDirectory: URL,
        output: URL,
        access: AccessLevel,
        schema: [URL],
        queries: [URL]
    ) {
        self.engine = engine
        self.generator = generator
        self.workDirectory = workDirectory
        self.output = output
        self.access = access
        self.schema = schema
        self.queries = queries
    }
}

/// Builds the schema, has Reylo analyze the queries, and writes the Swift for them.
public enum Generator {
    /// Runs one generation.
    ///
    /// The output file is rewritten only when its contents change, so an unchanged analysis
    /// does not recompile the target.
    ///
    /// - Throws: Every problem found, located in the schema or query file at fault.
    public static func generate(_ options: GenerateOptions) throws(Diagnostics) {
        let scratch = options.workDirectory.appending(path: "scratch")
        do {
            try? FileManager.default.removeItem(at: scratch)
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        } catch {
            throw Diagnostics("cannot create the scratch directory \(scratch.path): \(error)")
        }
        let database = try SchemaDatabase(path: scratch.appending(path: "schema.sqlite").path)
        for file in options.schema {
            try database.apply(file)
        }

        let requestFile = scratch.appending(path: "request.json")
        try EngineRun(engine: options.engine, directory: scratch).generate(
            queries: options.queries,
            generator: [options.generator.path, "respond", "--request", requestFile.path]
        )
        guard let data = FileManager.default.contents(atPath: requestFile.path) else {
            throw Diagnostics("reylo generate finished without running the generator")
        }
        let source = try render(
            GenerateRequest.decode(data),
            queries: options.queries,
            access: options.access,
            check: database.check
        )
        try write(source, to: options.output)
    }

    /// Turns Reylo's request into Swift.
    ///
    /// - Parameters:
    ///   - request: What `reylo generate` sent.
    ///   - queries: The query files Reylo was given, each of which must yield one statement;
    ///     `nil` takes the request's queries as they are.
    ///   - access: The access level of the generated declarations.
    ///   - check: A further check of each query, such as preparing it with this machine's SQLite.
    /// - Returns: The Swift file's contents.
    /// - Throws: Every problem in the request, located in the query file at fault.
    static func render(
        _ request: GenerateRequest,
        queries: [URL]?,
        access: AccessLevel,
        check: (QueryPlan) -> Diagnostic? = { _ in nil }
    ) throws(Diagnostics) -> String {
        let params = request.params
        guard request.method == "generate" else {
            throw Diagnostics("reylo generate called the method \(request.method), not generate")
        }
        guard params.version == ReyloEngine.version else {
            throw Diagnostics(
                "the engine is Reylo \(params.version), but this generator reads only Reylo "
                    + "\(ReyloEngine.version)'s preview protocol; use the engine swift-reylo pins"
            )
        }
        guard params.dialect.name == "sqlite" else {
            throw Diagnostics("the engine analyzed \(params.dialect.name), not SQLite")
        }

        var problems: [Diagnostic] = []
        var plans: [QueryPlan] = []
        var analyzed: Set<String> = []
        let given = Dictionary(
            (queries ?? []).map { (canonical($0.path), $0.path) },
            uniquingKeysWith: { first, _ in first }
        )
        for entry in params.queries {
            let resolved = entry.file.hasPrefix("/") ? entry.file : params.root + "/" + entry.file
            let key = canonical(resolved)
            analyzed.insert(key)
            do throws(Diagnostics) {
                plans.append(try QueryPlan(entry: entry, path: given[key] ?? resolved))
            } catch {
                problems += error.items
            }
        }
        for query in queries ?? [] where !analyzed.contains(canonical(query.path)) {
            problems.append(Diagnostic("Reylo found no statement in this file", file: query.path))
        }

        var types: [String: QueryPlan] = [:]
        for plan in plans {
            if let other = types[plan.typeName] {
                problems.append(
                    Diagnostic(
                        "\(other.fileName) and \(plan.fileName) both become the Swift type "
                            + "\(plan.typeName); rename one",
                        file: plan.path
                    )
                )
            }
            types[plan.typeName] = plan
        }
        problems += plans.compactMap(check)

        guard problems.isEmpty else { throw Diagnostics(problems) }
        return SwiftRenderer(access: access).render(
            plans,
            reylo: params.version,
            sqlite: params.dialect.version
        )
    }

    private static func canonical(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }

    private static func write(_ source: String, to output: URL) throws(Diagnostics) {
        let data = Data(source.utf8)
        guard FileManager.default.contents(atPath: output.path) != data else { return }
        do {
            try data.write(to: output, options: .atomic)
        } catch {
            throw Diagnostics("cannot write \(output.path): \(error)")
        }
    }
}
