import Foundation
import ReyloCodegenCore

/// The generator `ReyloPlugin` runs at build time.
///
/// ```
/// ReyloCodegen generate --engine <reylo> --generator <self> --work <dir> --output <file.swift>
///     [--access internal|package|public] [--schema <file.sql>]... --query <file.sql>...
/// ReyloCodegen respond --request <file.json>
/// ```
///
/// `generate` builds the schema in a scratch database, runs `reylo generate` with this
/// executable's `respond` as the generator, and writes the Swift. Problems print as
/// `file:line:column: error: message` and exit with status 1.
@main
enum ReyloCodegen {
    static func main() {
        var arguments = CommandLine.arguments.dropFirst()
        let command = arguments.popFirst()
        do throws(Diagnostics) {
            let options = try Options(arguments)
            switch command {
            case "generate":
                try Generator.generate(options.generate())
            case "respond":
                exit(
                    Respond.run(
                        requestPath: try options.one("request"),
                        input: .standardInput,
                        output: .standardOutput
                    )
                )
            default:
                throw Diagnostics(usage)
            }
        } catch {
            fail(error.description)
        }
    }

    static let usage = "usage: ReyloCodegen generate … | ReyloCodegen respond --request <file>"

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

/// `--name value` pairs; a name may repeat.
struct Options {
    private var values: [String: [String]] = [:]

    init(_ arguments: ArraySlice<String>) throws(Diagnostics) {
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            guard argument.hasPrefix("--"), let value = iterator.next() else {
                throw Diagnostics("\(argument) is not a --name value pair; \(ReyloCodegen.usage)")
            }
            values[String(argument.dropFirst(2)), default: []].append(value)
        }
    }

    func one(_ name: String) throws(Diagnostics) -> String {
        guard let values = values[name], values.count == 1 else {
            throw Diagnostics("pass --\(name) exactly once")
        }
        return values[0]
    }

    func generate() throws(Diagnostics) -> GenerateOptions {
        let known: Set = [
            "engine", "generator", "work", "output", "access", "schema", "query",
        ]
        if let unknown = values.keys.first(where: { !known.contains($0) }) {
            throw Diagnostics("unknown option --\(unknown)")
        }
        let access = values["access"]?.last ?? AccessLevel.internal.rawValue
        guard let level = AccessLevel(rawValue: access) else {
            throw Diagnostics("--access is \(access), not internal, package, or public")
        }
        return GenerateOptions(
            engine: try url(one("engine")),
            generator: try url(one("generator")),
            workDirectory: try url(one("work")),
            output: try url(one("output")),
            access: level,
            schema: (values["schema"] ?? []).map(url),
            queries: (values["query"] ?? []).map(url)
        )
    }

    private func url(_ path: String) -> URL {
        URL(fileURLWithPath: path)
    }
}
