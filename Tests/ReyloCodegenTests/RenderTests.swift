import Foundation
import Testing

@testable import ReyloCodegenCore

/// What the generated Swift promises for the captured fixture request.
@Suite("Rendering Reylo's analysis")
struct RenderTests {
    @Test("A repeated placeholder binds the same parameter at each position")
    func repeatedBind() throws {
        let source = try RequestFixture.render()
        #expect(
            source.contains(
                #"parameters: ["id", "owner_id", "title", "body", "now", "now"],"#
            )
        )
        #expect(
            source.contains(
                "arguments: [params.id, params.ownerId, params.title, params.body, params.now, params.now]"
            )
        )
        // The parameter appears once in Params, however often the SQL binds it.
        let block = try Self.block("CreateNote", in: source)
        #expect(block.components(separatedBy: "public let now: Swift.Int64").count == 2)
    }

    @Test(
        "The return type carries the row count Reylo inferred",
        arguments: [
            ("CreateNote", "throws -> Row {", "fetchExactlyOne"),
            ("GetNote", "throws -> Row? {", "fetchAtMostOne"),
            ("ListNotes", "throws -> [Row] {", "fetchAll"),
            ("DeleteTight", "throws {", "execute"),
        ]
    )
    func cardinality(type: String, signature: String, method: String) throws {
        let block = try Self.block(type, in: RequestFixture.render())
        #expect(block.contains(signature))
        #expect(block.contains("try query.\(method)("))
        #expect(block.contains("struct Row") == (method != "execute"))
    }

    @Test("Nullability follows the analysis, including a TEXT PRIMARY KEY a predicate narrows")
    func nullability() throws {
        let source = try RequestFixture.render()
        // `id text PRIMARY KEY` admits NULL, so listing notes may return one…
        #expect(try Self.block("ListNotes", in: source).contains("id: row.optionalText(0)"))
        // …but `WHERE id = :id` rules it out.
        #expect(try Self.block("GetNote", in: source).contains("id: row.text(0)"))
        let loose = try Self.block("GetLoose", in: source)
        #expect(loose.contains("note: row.optionalText(2)"))
        #expect(loose.contains("label: row.text(1)"))
    }

    @Test("Each SQLite type maps to one Swift type and reader")
    func types() throws {
        let loose = try Self.block("GetLoose", in: RequestFixture.render())
        for expected in [
            "public let count: Swift.Int64?", "public let ratio: Swift.Double?",
            "public let payload: Foundation.Data?", "public let flag: Swift.Bool",
            "public let big: Swift.Int64?", "public let code: Swift.String?",
            "flag: row.boolean(6)", "payload: row.optionalBlob(5)",
        ] {
            #expect(loose.contains(expected), "\(expected)")
        }
        let summary = try Self.block("SummarizeTight", in: RequestFixture.render())
        #expect(summary.contains("public let hasRows: Swift.Bool"))
        #expect(summary.contains("public let meanRatio: Swift.Double?"))
        // No parameters: no Params, and run takes the connection alone.
        #expect(!summary.contains("struct Params"))
        #expect(summary.contains("static func run(_ db: GRDB.Database) throws -> Row {"))
    }

    @Test("The access level reaches every declaration and import")
    func access() throws {
        let internalSource = try RequestFixture.render(access: .internal)
        #expect(!internalSource.contains("public "))
        #expect(internalSource.contains("\nimport GRDB\nimport Reylo\n"))
        #expect(internalSource.contains("import Foundation"))
        let publicSource = try RequestFixture.render(access: .public)
        #expect(publicSource.contains("\npublic import GRDB\npublic import Reylo\n"))
        #expect(try RequestFixture.render(access: .package).contains("package static func run"))
    }

    @Test("The leading SQL comment documents the query")
    func comment() throws {
        #expect(
            try RequestFixture.render().contains(
                """
                /// `insert_loose.sql`, an insert that returns exactly one row.
                ///
                /// SQLite has no boolean storage class, so `flag` binds the integer 0 or 1.
                public enum InsertLoose {
                """
            )
        )
    }

    @Test("The same request renders the same bytes")
    func deterministic() throws {
        #expect(try RequestFixture.render() == RequestFixture.render())
    }

    /// The declaration of one query type, from its doc comment to its closing brace.
    static func block(_ type: String, in source: String) throws -> String {
        let start = try #require(source.range(of: "enum \(type) {"))
        let end = try #require(source.range(of: "\n}\n", range: start.upperBound..<source.endIndex))
        return String(source[start.lowerBound..<end.upperBound])
    }
}
