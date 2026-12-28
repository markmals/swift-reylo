import Foundation
import GRDB
import Reylo
import ReyloFixtures
import Testing

/// Values SQLite stores that the generated types must read exactly or refuse.
@Suite("Storage classes")
struct StorageTests {
    @Test("Every Swift type round-trips, NULL included")
    func roundTrip() throws {
        try FixtureDatabase.make().write { db throws in
            let full = InsertLoose.Params(
                label: "full",
                note: "a\u{0}b é",
                count: .max,
                ratio: -0.5,
                payload: Data([0, 255]),
                flag: 1,
                big: .min,
                code: "ABC"
            )
            let id = try InsertLoose.run(db, full).id
            let row = try #require(try GetLoose.run(db, .init(id: id)))
            #expect(
                row
                    == GetLoose.Row(
                        id: id,
                        label: "full",
                        note: "a\u{0}b é",
                        count: .max,
                        ratio: -0.5,
                        payload: Data([0, 255]),
                        flag: true,
                        big: .min,
                        code: "ABC"
                    )
            )

            let empty = InsertLoose.Params(
                label: "",
                note: nil,
                count: nil,
                ratio: nil,
                payload: nil,
                flag: 0,
                big: nil,
                code: nil
            )
            let emptyRow = try #require(
                try GetLoose.run(db, .init(id: InsertLoose.run(db, empty).id))
            )
            #expect(
                (emptyRow.note, emptyRow.count, emptyRow.ratio, emptyRow.payload) == (
                    nil, nil, nil, nil
                )
            )
            #expect((emptyRow.label, emptyRow.flag) == ("", false))
        }
    }

    @Test("A row whose column is NULL is not the same result as no row")
    func nullVersusAbsent() throws {
        try FixtureDatabase.make().write { db throws in
            let id = try InsertLoose.run(db, .plain(label: "x")).id
            let row = try #require(try GetLoose.run(db, .init(id: id)))
            #expect(row.note == nil)
            #expect(try GetLoose.run(db, .init(id: id + 1)) == nil)
        }
    }

    @Test("An empty blob stays an empty blob, distinct from NULL")
    func emptyBlob() throws {
        try FixtureDatabase.make().write { db throws in
            try InsertTight.run(db, .init(label: "empty", count: nil, ratio: nil, payload: Data()))
            try InsertTight.run(db, .init(label: "null", count: nil, ratio: nil, payload: nil))
            #expect(try ListTight.run(db).map(\.payload) == [Data(), nil])
            let types = try String.fetchAll(
                db,
                sql: "SELECT typeof(payload) FROM tight ORDER BY id"
            )
            #expect(types == ["blob", "null"])
        }
    }

    @Test("Text keeps embedded NULs instead of stopping at the first")
    func embeddedNul() throws {
        try FixtureDatabase.make().write { db throws in
            let id = try InsertLoose.run(db, .plain(label: "x")).id
            try db.execute(
                sql: "UPDATE loose SET note = 'a' || char(0) || 'b' WHERE id = ?",
                arguments: [id]
            )
            let note = try #require(try GetLoose.run(db, .init(id: id))?.note)
            #expect(Array(note.utf8) == [0x61, 0x00, 0x62])
        }
    }

    /// A non-STRICT table stores whatever it is given; the generated reader refuses what its
    /// Swift type cannot hold exactly, naming the query, the column, and both storage classes.
    @Test(
        "A value of another storage class throws instead of converting",
        arguments: [
            (
                "label = X'6869'",
                ReyloError.storageMismatch(
                    query: "get_loose.sql",
                    column: "label",
                    expected: .text,
                    actual: .blob
                )
            ),
            // A TEXT column turns a number into text, but keeps a blob a blob.
            (
                "note = zeroblob(2)",
                .storageMismatch(
                    query: "get_loose.sql",
                    column: "note",
                    expected: .text,
                    actual: .blob
                )
            ),
            (
                "count = 1.5",
                .storageMismatch(
                    query: "get_loose.sql",
                    column: "count",
                    expected: .integer,
                    actual: .real
                )
            ),
            (
                "count = 'twelve'",
                .storageMismatch(
                    query: "get_loose.sql",
                    column: "count",
                    expected: .integer,
                    actual: .text
                )
            ),
            (
                "ratio = 'half'",
                .storageMismatch(
                    query: "get_loose.sql",
                    column: "ratio",
                    expected: .real,
                    actual: .text
                )
            ),
            (
                "payload = 'text'",
                .storageMismatch(
                    query: "get_loose.sql",
                    column: "payload",
                    expected: .blob,
                    actual: .text
                )
            ),
            ("flag = 2", .invalidBoolean(query: "get_loose.sql", column: "flag", value: 2)),
            (
                "flag = 'yes'",
                .storageMismatch(
                    query: "get_loose.sql",
                    column: "flag",
                    expected: .integer,
                    actual: .text
                )
            ),
            (
                "big = 1e300",
                .storageMismatch(
                    query: "get_loose.sql",
                    column: "big",
                    expected: .integer,
                    actual: .real
                )
            ),
            ("label = CAST(X'FF' AS TEXT)", .invalidUTF8(query: "get_loose.sql", column: "label")),
            ("note = CAST(X'61C3' AS TEXT)", .invalidUTF8(query: "get_loose.sql", column: "note")),
        ]
    )
    func malformedRows(assignment: String, error: ReyloError) throws {
        try FixtureDatabase.make().write { db throws in
            let id = try InsertLoose.run(db, .plain(label: "fine")).id
            try db.execute(sql: "UPDATE loose SET \(assignment) WHERE id = ?", arguments: [id])
            #expect(throws: error) { try GetLoose.run(db, .init(id: id)) }
        }
    }

    @Test("A NaN argument throws instead of binding NULL")
    func notANumber() throws {
        try FixtureDatabase.make().write { db throws in
            #expect(throws: ReyloError.notANumber(query: "insert_tight.sql", parameter: "ratio")) {
                try InsertTight.run(db, .init(label: "nan", count: nil, ratio: .nan, payload: nil))
            }
            // Infinity is a REAL SQLite stores.
            try InsertTight.run(db, .init(label: "inf", count: nil, ratio: .infinity, payload: nil))
            #expect(try ListTight.run(db).map(\.ratio) == [.infinity])
        }
    }

    @Test("A database whose schema drifted from the analyzed one throws, never traps")
    func schemaDrift() throws {
        let queue = try DatabaseQueue()
        try queue.write { db throws in
            // `title` lost NOT NULL, and `tight` gained a column `SELECT *` now returns.
            try db.execute(
                sql: """
                    CREATE TABLE notes (id TEXT PRIMARY KEY, owner_id TEXT, title TEXT, body TEXT,
                        created_at INTEGER, updated_at INTEGER);
                    INSERT INTO notes VALUES ('n1', 'alice', NULL, '', 1, 1);
                    CREATE TABLE tight (id INTEGER PRIMARY KEY, label TEXT NOT NULL, count INTEGER,
                        ratio REAL, payload BLOB, extra TEXT) STRICT;
                    """
            )
            #expect(
                throws: ReyloError.storageMismatch(
                    query: "get_note.sql",
                    column: "title",
                    expected: .text,
                    actual: .null
                )
            ) { try GetNote.run(db, .init(ownerId: "alice", id: "n1")) }
            #expect(
                throws: ReyloError.columnMismatch(
                    query: "list_tight.sql",
                    expected: ["id", "label", "count", "ratio", "payload"],
                    actual: ["id", "label", "count", "ratio", "payload", "extra"]
                )
            ) { try ListTight.run(db) }
        }
    }
}

extension InsertLoose.Params {
    static func plain(label: String) -> Self {
        .init(
            label: label,
            note: nil,
            count: nil,
            ratio: nil,
            payload: nil,
            flag: 0,
            big: nil,
            code: nil
        )
    }
}
