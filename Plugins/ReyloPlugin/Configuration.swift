import Foundation

/// A target's `reylo.json`, which names its SQL.
///
/// ```json
/// {
///     "schema": ["Schema"],
///     "queries": ["Queries"],
///     "access": "public"
/// }
/// ```
///
/// Paths are relative to the target's directory and may leave it, so SQL shared with a server
/// can stay where the server keeps it. A path names a `.sql` file or a directory, whose `.sql`
/// files count in path order, recursively. `schema` lists the files that build the schema
/// (migrations, or a single schema file), run in the order listed; it may be empty. `queries`
/// lists the query files, one statement each. `access` is `internal` (the default), `package`,
/// or `public`.
struct Configuration {
    static let fileName = "reylo.json"
    private static let keys: Set<String> = ["schema", "queries", "access"]
    private static let accessLevels: Set<String> = ["internal", "package", "public"]

    let file: URL
    let schema: [URL]
    let queries: [URL]
    let access: String

    init(directory: URL) throws {
        file = directory.appending(path: Self.fileName)
        guard let data = FileManager.default.contents(atPath: file.path) else {
            throw PluginError(
                "\(directory.path) has no \(Self.fileName); add one that lists the target's "
                    + #"schema and query files, such as {"schema": ["Schema"], "queries": ["Queries"]}"#
            )
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw PluginError("\(file.path) is not a JSON object")
        }
        if let unknown = Set(object.keys).subtracting(Self.keys).sorted().first {
            throw PluginError(
                "\(file.path) has \"\(unknown)\"; it reads only \(Self.keys.sorted())"
            )
        }
        let access = object["access"] ?? "internal"
        guard let access = access as? String, Self.accessLevels.contains(access) else {
            throw PluginError(#"\#(file.path): "access" is internal, package, or public"#)
        }
        self.access = access
        schema = try Self.files(object["schema"] ?? [String](), key: "schema", in: directory, file)
        queries = try Self.files(object["queries"] as Any, key: "queries", in: directory, file)
        guard !queries.isEmpty else {
            throw PluginError(#"\#(file.path): "queries" names no .sql file"#)
        }
        let all = schema + queries
        if let repeated = Dictionary(grouping: all, by: \.path).first(where: { $1.count > 1 }) {
            throw PluginError("\(file.path) names \(repeated.key) more than once")
        }
    }

    private static func files(
        _ value: Any,
        key: String,
        in directory: URL,
        _ file: URL
    ) throws -> [URL] {
        guard let paths = value as? [String] else {
            throw PluginError(#"\#(file.path): "\#(key)" is a list of paths"#)
        }
        return try paths.flatMap { path in
            let url = directory.appending(path: path).standardizedFileURL
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                throw PluginError(#"\#(file.path): "\#(key)" names \#(path), which does not exist"#)
            }
            guard isDirectory.boolValue else { return [url] }
            let found = try sqlFiles(in: url)
            guard !found.isEmpty else {
                throw PluginError(
                    #"\#(file.path): "\#(key)" names \#(path), which holds no .sql file"#
                )
            }
            return found
        }
    }

    private static func sqlFiles(in directory: URL) throws -> [URL] {
        guard
            let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        else { throw PluginError("cannot list \(directory.path)") }
        return enumerator.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "sql" }
            .map(\.standardizedFileURL)
            .sorted { $0.path < $1.path }
    }
}
