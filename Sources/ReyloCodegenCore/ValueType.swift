/// The Swift type of a parameter or column, which is also the one SQLite storage class its
/// reader accepts.
///
/// Reylo describes SQLite values with Reylo Type Defs. A `STRICT` table's column is the type of
/// its storage class; any other table's column is a `union` of every storage class its affinity
/// admits, labeled with its declared type. The generator picks the Swift type from that declared
/// type, as Reylo's own Rust mapping does, and the runtime rejects the union's other members
/// instead of converting them.
enum ValueType: Hashable, Sendable {
    case text
    case integer
    case real
    case blob
    case boolean

    /// The Swift type, qualified so a type in the consumer's module cannot shadow it.
    var swiftType: String {
        switch self {
        case .text: "Swift.String"
        case .integer: "Swift.Int64"
        case .real: "Swift.Double"
        case .blob: "Foundation.Data"
        case .boolean: "Swift.Bool"
        }
    }

    /// The `ReyloRow` method that reads a non-NULL value; `optional` + its capitalized name reads
    /// a nullable one.
    var reader: String {
        switch self {
        case .text: "text"
        case .integer: "integer"
        case .real: "real"
        case .blob: "blob"
        case .boolean: "boolean"
        }
    }
}

/// Why a Reylo type has no Swift type here.
///
/// The reason reads as the end of a sentence that starts with the slot, such as "column title".
struct TypeProblem: Error {
    let reason: String
}

extension ValueType {
    /// The fields every kind may carry; none of them changes which values a type holds.
    private static let descriptive: Set<String> = ["kind", "label", "comment", "title", "ext"]

    /// The fields each supported kind may carry beyond ``descriptive``.
    ///
    /// These are the fields Reylo 0.13.0 defines. A field outside this list may widen the type, so
    /// it fails the build rather than being ignored.
    private static let fields: [String: Set<String>] = [
        "boolean": [],
        "integer": ["bits", "unsigned", "min", "max", "multiple_of"],
        "float": [
            "exponent_bits", "mantissa_bits", "infinity", "nan", "min", "max", "exclusive_min",
            "exclusive_max", "multiple_of",
        ],
        "string": [
            "encoding", "ill_formed", "code_points", "size", "pattern", "media_type", "format",
        ],
        "bytes": ["size", "media_type"],
        "literal": ["type", "value", "name"],
        "enum": ["type", "values"],
        "union": ["members"],
    ]

    /// Maps a Reylo type to its Swift type.
    ///
    /// - Parameters:
    ///   - type: The slot's `type`.
    ///   - cast: How the SQL would cast this slot, shown in the hint, such as `:id::integer`.
    /// - Throws: Why the type has no Swift type, with a hint at the cast that would give it one.
    init(reylo type: JSONValue, cast: (String) -> String) throws(TypeProblem) {
        let object = try Self.object(type)
        let kind = object["kind"]?.string ?? ""
        if kind == "union" {
            self = try Self.union(object, cast: cast)
        } else {
            self = try Self.single(object, cast: cast)
        }
    }

    private static func object(_ type: JSONValue) throws(TypeProblem) -> [String: JSONValue] {
        guard let object = type.object, let kind = object["kind"]?.string else {
            throw TypeProblem(reason: "has a type without a kind: \(type.compact)")
        }
        guard let allowed = fields[kind] else {
            throw TypeProblem(reason: unsupported(kind))
        }
        let unknown = Set(object.keys).subtracting(descriptive).subtracting(allowed).sorted()
        guard unknown.isEmpty else {
            throw TypeProblem(
                reason:
                    "has a Reylo `\(kind)` type with \(unknown.map { "`\($0)`" }.joined(separator: ", ")), "
                    + "which Reylo \(ReyloEngine.version)'s types do not define: \(type.compact)"
            )
        }
        return object
    }

    private static func unsupported(_ kind: String) -> String {
        switch kind {
        case "unknown":
            "has no type SQLite can tell (Reylo infers `unknown`)"
        case "json":
            "is JSON that SQLite builds, which the generator does not decode"
        case "null":
            "is always NULL"
        default:
            "has the Reylo type `\(kind)`, which the generator does not map to Swift"
        }
    }

    private static func single(
        _ object: [String: JSONValue],
        cast: (String) -> String
    ) throws(TypeProblem) -> ValueType {
        let type = JSONValue.object(object)
        switch object["kind"]?.string {
        case "boolean":
            return .boolean
        case "integer":
            let bits = object["bits"]?.int ?? .max
            let unsigned = object["unsigned"]?.bool == true
            guard bits < 64 || (bits == 64 && !unsigned) else {
                throw TypeProblem(reason: "is an integer wider than Int64: \(type.compact)")
            }
            return .integer
        case "float":
            guard let exponent = object["exponent_bits"]?.int, exponent <= 11,
                let mantissa = object["mantissa_bits"]?.int, mantissa <= 52
            else {
                throw TypeProblem(reason: "is a float wider than Double: \(type.compact)")
            }
            return .real
        case "string":
            let encoding = object["encoding"]?.string ?? "UTF-8"
            guard encoding == "UTF-8" else {
                throw TypeProblem(reason: "is \(encoding) text, not UTF-8: \(type.compact)")
            }
            return .text
        case "bytes":
            return .blob
        default:
            // A literal or an enum holds values of its `type`.
            guard let base = object["type"] else {
                throw TypeProblem(reason: "has no base type: \(type.compact)")
            }
            return try ValueType(reylo: base, cast: cast)
        }
    }

    /// A non-`STRICT` column: the Swift type follows its declared type, by SQLite's affinity rules
    /// with `BOOLEAN` read as Reylo reads it.
    private static func union(
        _ object: [String: JSONValue],
        cast: (String) -> String
    ) throws(TypeProblem) -> ValueType {
        let type = JSONValue.object(object)
        var members: Set<ValueType> = []
        for member in object["members"]?.array ?? [] {
            let memberObject = try Self.object(member)
            guard memberObject["kind"]?.string != "union",
                let storage = try? single(memberObject, cast: cast), storage != .boolean
            else {
                throw TypeProblem(reason: "may hold values of several types: \(type.compact)")
            }
            members.insert(storage)
        }
        guard let declared = object["label"]?.string else {
            throw TypeProblem(
                reason: "may hold values of several types; cast it, as in \(cast("integer"))"
            )
        }
        let chosen = affinity(of: declared)
        let storage: ValueType? = chosen == .boolean ? .integer : chosen
        guard let chosen, let storage, members.contains(storage) else {
            throw TypeProblem(
                reason: "is declared \(declared), which SQLite stores as an integer, a real "
                    + "number, or text; cast it, as in \(cast("integer"))"
            )
        }
        return chosen
    }

    /// SQLite's column affinity rules (section 3.1 of https://sqlite.org/datatype3.html), in
    /// their order, mapped to the Swift type of the affinity's own storage class. `NUMERIC`
    /// affinity has none, except for `BOOLEAN` and `BOOL`.
    private static func affinity(of declared: String) -> ValueType? {
        let name = declared.uppercased()
        if name.contains("INT") { return .integer }
        if ["CHAR", "CLOB", "TEXT"].contains(where: name.contains) { return .text }
        if name.contains("BLOB") { return .blob }
        if ["REAL", "FLOA", "DOUB"].contains(where: name.contains) { return .real }
        if name == "BOOLEAN" || name == "BOOL" { return .boolean }
        return nil
    }
}
