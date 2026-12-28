/// One build-time problem, printed the way compilers print theirs so Xcode and SwiftPM attach it
/// to the file and line.
public struct Diagnostic: Hashable, Sendable, CustomStringConvertible {
    /// The absolute path of the file at fault, if one is.
    public let file: String?
    /// The one-based line in `file`.
    public let line: Int
    /// The one-based column in `file`.
    public let column: Int
    /// What is wrong, and where possible how to fix it.
    public let message: String

    /// Creates a diagnostic.
    public init(_ message: String, file: String? = nil, line: Int = 1, column: Int = 1) {
        self.message = message
        self.file = file
        self.line = line
        self.column = column
    }

    /// `file:line:column: error: message`, or `error: message` without a file.
    public var description: String {
        guard let file else { return "error: \(message)" }
        return "\(file):\(line):\(column): error: \(message)"
    }
}

/// The problems that stopped generation, each reported at once.
public struct Diagnostics: Error, Sendable, CustomStringConvertible {
    /// Every problem found, in input order.
    public let items: [Diagnostic]

    /// Collects problems found one by one.
    public init(_ items: [Diagnostic]) {
        self.items = items
    }

    /// A single problem.
    public init(_ message: String, file: String? = nil, line: Int = 1, column: Int = 1) {
        items = [Diagnostic(message, file: file, line: line, column: column)]
    }

    /// One line per problem.
    public var description: String {
        items.map(\.description).joined(separator: "\n")
    }
}

/// The Reylo release whose preview generator protocol and type definitions this generator reads.
public enum ReyloEngine {
    /// The only Reylo version the generator accepts requests from. `Engine/reylo-engine.json`
    /// pins the same release; upgrading means re-checking the protocol, then changing both.
    public static let version = "0.13.0"

    /// The `$schema` every statement descriptor of that release carries.
    static let typeDefinitions = "https://reylo.dev/typedefs/preview.json"
}
