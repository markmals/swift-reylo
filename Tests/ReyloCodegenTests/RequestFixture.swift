import Foundation
import Testing

@testable import ReyloCodegenCore

/// The request Reylo 0.13.0's `reylo generate` sent for `Tests/ReyloFixtures`, captured with its
/// schema payload removed and its paths made relative to `/fixture`.
enum RequestFixture {
    static func json() throws -> [String: Any] {
        let url = try #require(
            Bundle.module.url(forResource: "Requests/fixtures", withExtension: "json")
        )
        return try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        )
    }

    /// The captured request, after `change` edits its JSON.
    static func request(_ change: (inout [String: Any]) throws -> Void = { _ in }) throws
        -> GenerateRequest
    {
        var json = try json()
        try change(&json)
        return try GenerateRequest.decode(JSONSerialization.data(withJSONObject: json))
    }

    /// Renders the captured request, after `change` edits its JSON.
    static func render(
        access: AccessLevel = .public,
        _ change: (inout [String: Any]) throws -> Void = { _ in }
    ) throws -> String {
        try Generator.render(request(change), queries: nil, access: access)
    }

    /// The messages rendering reports, after `change` edits the request's JSON.
    static func problems(_ change: (inout [String: Any]) throws -> Void) throws -> [String] {
        do {
            _ = try render(change)
            return []
        } catch let error as Diagnostics {
            return error.items.map(\.message)
        }
    }
}

extension Dictionary where Key == String, Value == Any {
    /// Edits the entry of one query file in a request's `params.queries`.
    mutating func query(_ file: String, _ change: (inout [String: Any]) throws -> Void) throws {
        var params = try #require(self["params"] as? [String: Any])
        var queries = try #require(params["queries"] as? [[String: Any]])
        let index = try #require(queries.firstIndex { $0["file"] as? String == "Queries/\(file)" })
        try change(&queries[index])
        params["queries"] = queries
        self["params"] = params
    }

    /// Edits one slot of a query entry's descriptor: a parameter or a column.
    mutating func slot(
        _ list: String,
        _ name: String,
        _ change: (inout [String: Any]) throws -> Void
    ) throws {
        var descriptor = try #require(self["descriptor"] as? [String: Any])
        var container =
            list == "params" ? descriptor : try #require(descriptor["result"] as? [String: Any])
        let key = list == "params" ? "params" : "columns"
        var slots = try #require(container[key] as? [[String: Any]])
        let index = try #require(slots.firstIndex { $0["name"] as? String == name })
        try change(&slots[index])
        container[key] = slots
        if list == "params" {
            descriptor = container
        } else {
            descriptor["result"] = container
        }
        self["descriptor"] = descriptor
    }
}
