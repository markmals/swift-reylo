import Foundation
import Testing

@testable import ReyloCodegenCore

/// The pieces around Reylo's analysis: the engine's messages, the JSON-RPC answer, the scratch
/// schema, and the pinned version.
@Suite("Running the engine")
struct EngineTests {
    @Test("Reylo's query diagnostics keep their location and the SQL they quote")
    func engineDiagnostics() {
        let log = """
            /work/Queries/bad.sql:1:12: no such column: nope
              select id, nope
                         ^^^^
            ✗ 1 query has errors
            """
        #expect(
            EngineRun.diagnostics(in: log) == [
                Diagnostic(
                    "no such column: nope\n  select id, nope\n             ^^^^",
                    file: "/work/Queries/bad.sql",
                    line: 1,
                    column: 12
                )
            ]
        )
    }

    @Test("The generator stores Reylo's request and answers with its id")
    func respond() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let requestPath = directory.appending(path: "request.json").path
        let request = #"{"jsonrpc":"2.0","id":7,"method":"generate","params":{}}"#

        let (status, answer) = try exchange(request, requestPath: requestPath)
        #expect(status == 0)
        #expect(answer["jsonrpc"] as? String == "2.0")
        #expect(answer["id"] as? Int == 7)
        #expect(answer["result"] is NSNull)
        #expect(try String(contentsOfFile: requestPath, encoding: .utf8) == request)

        let (failed, error) = try exchange("not json", requestPath: requestPath)
        #expect(failed == 1)
        #expect(error["id"] is NSNull)
        #expect(error["error"] != nil)
    }

    @Test("A schema statement SQLite rejects is located in its file")
    func schemaError() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let schema = directory.appending(path: "0001_schema.sql")
        try Data("CREATE TABLE a (x TEXT);\n\nCREATE TABLE b (y TEXT,, z);\n".utf8).write(
            to: schema
        )
        let database = try SchemaDatabase(path: directory.appending(path: "schema.sqlite").path)
        let error = #expect(throws: Diagnostics.self) { try database.apply(schema) }
        let item = try #require(error?.items.first)
        #expect(item.file == schema.path)
        #expect(item.line == 3)
        #expect(item.column == 24)
        #expect(item.message.contains("syntax error"))
    }

    @Test("A query this machine's SQLite cannot prepare is refused")
    func hostSQLite() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try SchemaDatabase(path: directory.appending(path: "schema.sqlite").path)
        // The scratch database has no `notes` table, as an older SQLite would lack a function.
        let error = #expect(throws: Diagnostics.self) {
            try Generator.render(
                RequestFixture.request(),
                queries: nil,
                access: .internal,
                check: database.check
            )
        }
        #expect(error?.items.contains { $0.message.contains("no such table: notes") } == true)
    }

    @Test("The generator reads the Reylo release the package pins")
    func pinnedVersion() throws {
        let lock = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Engine/reylo-engine.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: lock)) as? [String: Any]
        #expect(json?["version"] as? String == ReyloEngine.version)
    }

    private func exchange(
        _ request: String,
        requestPath: String
    ) throws -> (Int32, [String: Any]) {
        let input = Pipe()
        let output = Pipe()
        input.fileHandleForWriting.write(Data(request.utf8))
        try input.fileHandleForWriting.close()
        let status = Respond.run(
            requestPath: requestPath,
            input: input.fileHandleForReading,
            output: output.fileHandleForWriting
        )
        try output.fileHandleForWriting.close()
        let line = output.fileHandleForReading.readDataToEndOfFile()
        #expect(line.last == UInt8(ascii: "\n"))
        let answer = try JSONSerialization.jsonObject(with: line) as? [String: Any]
        return (status, try #require(answer))
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "reylo-codegen-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
