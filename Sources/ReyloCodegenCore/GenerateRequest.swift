internal import Foundation

/// The one JSON-RPC request `reylo generate` sends a generator.
///
/// Reylo calls its generator protocol a preview until 1.0, so this mirrors only what Reylo
/// 0.13.0 sends and the generator reads. Envelope fields it does not read are ignored; the parts
/// that decide generated code (types, bindings, cardinality) are checked strictly by
/// ``QueryPlan`` and ``ValueType``.
struct GenerateRequest: Decodable, Sendable {
    let id: JSONValue
    let method: String
    let params: GenerateParams
}

struct GenerateParams: Decodable, Sendable {
    let version: String
    let dialect: Dialect
    let root: String
    let queries: [QueryEntry]
}

struct Dialect: Decodable, Hashable, Sendable {
    let name: String
    let version: String
}

struct QueryEntry: Decodable, Sendable {
    let file: String
    let descriptor: StatementDescriptor
    let text: QueryText
    let bind: QueryBind
}

struct StatementDescriptor: Decodable, Sendable {
    enum CodingKeys: String, CodingKey {
        case schema = "$schema"
        case dialect, sql, binds, kind, comment, params, result, types, diagnostics
    }

    let schema: String
    let dialect: Dialect
    let sql: String
    let binds: [String]?
    let kind: String?
    let comment: String?
    /// Each a `Param` slot, read by ``Member``.
    let params: [JSONValue]
    let result: ResultTable
    let types: [String: JSONValue]?
    let diagnostics: [EngineDiagnostic]
}

struct ResultTable: Decodable, Sendable {
    let kind: String
    let cardinality: String
    /// Each a `Field` slot, read by ``Member``.
    let columns: [JSONValue]
}

struct EngineDiagnostic: Decodable, Sendable {
    let message: String
}

struct QueryText: Decodable, Sendable {
    let strings: [String]
    let slots: [Slot]
}

struct Slot: Decodable, Sendable {
    let index: Int
    let token: String
}

struct QueryBind: Decodable, Sendable {
    let by: String
    let order: [Int]?
}

extension GenerateRequest {
    /// Decodes a request, naming what Reylo sent that this generator cannot read.
    static func decode(_ data: Data) throws(Diagnostics) -> GenerateRequest {
        do {
            return try JSONDecoder().decode(GenerateRequest.self, from: data)
        } catch {
            throw Diagnostics(
                "reylo generate sent a request this generator cannot read (\(describe(error))); "
                    + "the generator reads Reylo \(ReyloEngine.version)'s preview protocol"
            )
        }
    }

    private static func describe(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return "\(error)" }
        switch error {
        case .keyNotFound(let key, let context):
            return "no \(path(context.codingPath + [key]))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "unexpected value at \(path(context.codingPath))"
        case .dataCorrupted(let context):
            return "invalid JSON at \(path(context.codingPath))"
        @unknown default:
            return "\(error)"
        }
    }

    private static func path(_ keys: [any CodingKey]) -> String {
        keys.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
    }
}
