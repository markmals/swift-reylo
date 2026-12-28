import Foundation
import Testing

@testable import ReyloCodegenCore

/// Requests the generator must refuse, each with a message that names the cause.
///
/// Reylo's generator protocol is a preview, so a field, kind, or version this generator was not
/// written for fails the build instead of being guessed at.
@Suite("Refusing what the generator cannot represent")
struct RejectionTests {
    @Test("Another Reylo version is refused before anything is read")
    func versionMismatch() throws {
        let error = #expect(throws: Diagnostics.self) {
            try RequestFixture.render { json in
                var params = json["params"] as! [String: Any]
                params["version"] = "0.14.0"
                json["params"] = params
            }
        }
        #expect(error?.description.contains("Reylo 0.14.0") == true)
        #expect(error?.description.contains("Reylo \(ReyloEngine.version)") == true)
    }

    @Test("A descriptor in another type definitions format is refused")
    func typeDefinitionsMismatch() throws {
        let problems = try RequestFixture.problems { json in
            try json.query("get_note.sql") { entry in
                var descriptor = entry["descriptor"] as! [String: Any]
                descriptor["$schema"] = "https://reylo.dev/typedefs/v1.json"
                entry["descriptor"] = descriptor
            }
        }
        #expect(problems.contains { $0.contains("https://reylo.dev/typedefs/v1.json") })
    }

    @Test(
        "A type with no Swift mapping names the slot and how to cast it",
        arguments: [
            (#"{"kind": "unknown"}"#, "column title has no type SQLite can tell"),
            (#"{"kind": "json"}"#, "column title is JSON that SQLite builds"),
            (#"{"kind": "decimal"}"#, "column title has the Reylo type `decimal`"),
            (
                #"{"kind": "integer", "bits": 64, "unsigned": true}"#,
                "column title is an integer wider than Int64"
            ),
            (#"{"kind": "string", "encoding": "UTF-16"}"#, "column title is UTF-16 text"),
            (
                #"{"kind": "string", "encoding": "UTF-8", "widens": true}"#,
                "`widens`, which Reylo 0.13.0's types do not define"
            ),
            (
                #"{"kind": "union", "label": "NUMERIC", "members": [{"kind": "integer", "bits": 64}, {"kind": "string"}]}"#,
                "column title is declared NUMERIC, which SQLite stores as an integer, a real "
                    + "number, or text; cast it, as in `cast(… as integer) as title`"
            ),
            (
                #"{"kind": "union", "members": [{"kind": "string"}, {"kind": "bytes"}]}"#,
                "column title may hold values of several types"
            ),
        ]
    )
    func unsupportedColumnType(type: String, message: String) throws {
        let type = try JSONSerialization.jsonObject(with: Data(type.utf8))
        let problems = try RequestFixture.problems { json in
            try json.query("get_note.sql") { entry in
                try entry.slot("columns", "title") { $0["type"] = type }
            }
        }
        #expect(problems.contains { $0.contains(message) }, "\(problems)")
    }

    @Test("A parameter of NUMERIC affinity asks for a cast in the parameter's own syntax")
    func untypedParameter() throws {
        let problems = try RequestFixture.problems { json in
            try json.query("insert_loose.sql") { entry in
                try entry.slot("params", "flag") {
                    $0["type"] = [
                        "kind": "union", "label": "NUMERIC",
                        "members": [["kind": "integer", "bits": 64], ["kind": "bytes"]],
                    ]
                }
            }
        }
        #expect(
            problems.contains {
                $0.contains("parameter :flag is declared NUMERIC")
                    && $0.contains("`:flag::integer`")
            }
        )
    }

    @Test("Two query files that become one Swift type are both named")
    func typeCollision() throws {
        let problems = try RequestFixture.problems { json in
            try json.query("get_loose.sql") { $0["file"] = "Queries/admin/get-note.sql" }
        }
        #expect(
            problems == [
                "get-note.sql and get_note.sql both become the Swift type GetNote; rename one"
            ]
        )
    }

    @Test(
        "A name that is not a plain Swift identifier asks for an alias",
        arguments: [
            ("class", "column class cannot name a Swift property"),
            ("Weird Name", "column Weird Name cannot name a Swift property"),
            ("2x", "column 2x cannot name a Swift property"),
        ]
    )
    func memberNames(name: String, message: String) throws {
        let problems = try RequestFixture.problems { json in
            try json.query("get_note.sql") { entry in
                try entry.slot("columns", "title") { $0["name"] = name }
            }
        }
        #expect(problems.contains { $0.contains(message) }, "\(problems)")
    }

    @Test("Two columns that become one Swift property are both named")
    func memberCollision() throws {
        let problems = try RequestFixture.problems { json in
            try json.query("get_note.sql") { entry in
                try entry.slot("columns", "title") { $0["name"] = "createdAt" }
            }
        }
        #expect(
            problems.contains {
                $0.contains("column createdAt and column created_at both become `createdAt`")
            }
        )
    }

    @Test("Placeholder metadata that does not reassemble the SQL is refused")
    func inconsistentBinding() throws {
        let byName = try RequestFixture.problems { json in
            try json.query("create_note.sql") { $0["bind"] = ["by": "name"] }
        }
        #expect(byName.contains { $0.contains("binds its parameters by name") })
        let reordered = try RequestFixture.problems { json in
            try json.query("create_note.sql") { entry in
                entry["bind"] = ["by": "position", "order": [0, 1, 2, 3, 4, 3]]
            }
        }
        #expect(
            reordered.contains { $0.contains("placeholders, bind order, and SQL do not agree") }
        )
    }

    @Test("Optional parameters, unknown cardinalities, and Reylo diagnostics are refused")
    func otherShapes() throws {
        let optional = try RequestFixture.problems { json in
            try json.query("get_note.sql") { entry in
                try entry.slot("params", "id") { $0["optional"] = true }
            }
        }
        #expect(optional.contains { $0.contains("parameter :id is optional") })
        let cardinality = try RequestFixture.problems { json in
            try json.query("get_note.sql") { entry in
                var descriptor = entry["descriptor"] as! [String: Any]
                var result = descriptor["result"] as! [String: Any]
                result["cardinality"] = "at_least_one"
                descriptor["result"] = result
                entry["descriptor"] = descriptor
            }
        }
        #expect(cardinality.contains { $0.contains("cardinality \"at_least_one\"") })
        let diagnosed = try RequestFixture.problems { json in
            try json.query("get_note.sql") { entry in
                var descriptor = entry["descriptor"] as! [String: Any]
                descriptor["diagnostics"] = [
                    ["message": "no such column: nope", "start": 0, "end": 4]
                ]
                entry["descriptor"] = descriptor
            }
        }
        #expect(diagnosed == ["no such column: nope"])
    }

    @Test("A query file Reylo found no statement in is named")
    func missingStatement() throws {
        let request = try RequestFixture.request()
        let error = #expect(throws: Diagnostics.self) {
            try Generator.render(
                request,
                queries: [URL(fileURLWithPath: "/fixture/Queries/empty.sql")],
                access: .internal
            )
        }
        #expect(error?.items.map(\.file) == ["/fixture/Queries/empty.sql"])
    }

    @Test("A request missing a field the generator reads names the field")
    func malformedRequest() throws {
        let error = #expect(throws: Diagnostics.self) {
            try RequestFixture.request { json in
                try json.query("get_note.sql") { $0["text"] = nil }
            }
        }
        #expect(error?.description.contains("no .params.queries[4].text") == true)
    }
}
