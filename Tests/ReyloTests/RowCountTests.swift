import GRDB
import Reylo
import Testing

/// The row counts a `ReyloQuery` enforces, with queries written by hand as generated code would.
@Suite("Row counts")
struct RowCountTests {
    private static let twoRows = ReyloQuery(
        name: "two.sql",
        sql: "SELECT 1 AS n UNION ALL SELECT 2",
        parameters: [],
        columns: ["n"]
    )
    private static let noRows = ReyloQuery(
        name: "none.sql",
        sql: "SELECT 1 AS n WHERE ? = 0",
        parameters: ["flag"],
        columns: ["n"]
    )

    @Test("Exactly one row: none and two are both errors")
    func exactlyOne() throws {
        try DatabaseQueue().read { db throws in
            #expect(throws: ReyloError.noRow(query: "none.sql")) {
                try Self.noRows.fetchExactlyOne(db, arguments: [1]) { try $0.integer(0) }
            }
            #expect(throws: ReyloError.tooManyRows(query: "two.sql")) {
                try Self.twoRows.fetchExactlyOne(db, arguments: []) { try $0.integer(0) }
            }
            #expect(try Self.noRows.fetchExactlyOne(db, arguments: [0]) { try $0.integer(0) } == 1)
        }
    }

    @Test("At most one row: none is nil, two is an error")
    func atMostOne() throws {
        try DatabaseQueue().read { db throws in
            #expect(try Self.noRows.fetchAtMostOne(db, arguments: [1]) { try $0.integer(0) } == nil)
            #expect(throws: ReyloError.tooManyRows(query: "two.sql")) {
                try Self.twoRows.fetchAtMostOne(db, arguments: []) { try $0.integer(0) }
            }
        }
    }

    @Test("Any number of rows, in order")
    func all() throws {
        try DatabaseQueue().read { db throws in
            #expect(try Self.twoRows.fetchAll(db, arguments: []) { try $0.integer(0) } == [1, 2])
            #expect(try Self.noRows.fetchAll(db, arguments: [1]) { try $0.integer(0) }.isEmpty)
        }
    }

    @Test("A statement analyzed as returning no rows must not prepare with columns")
    func execute() throws {
        try DatabaseQueue().read { db throws in
            let mislabeled = ReyloQuery(
                name: "rows.sql",
                sql: "SELECT 1 AS n",
                parameters: [],
                columns: []
            )
            #expect(
                throws: ReyloError.columnMismatch(query: "rows.sql", expected: [], actual: ["n"])
            ) { try mislabeled.execute(db, arguments: []) }
        }
    }

    @Test("A write that returns a second row throws, and GRDB rolls the write back")
    func writeReturningTooMany() throws {
        let queue = try DatabaseQueue()
        try queue.write { db throws in
            try db.execute(sql: "CREATE TABLE t (x INTEGER); INSERT INTO t VALUES (1), (2)")
        }
        let update = ReyloQuery(
            name: "bump.sql",
            sql: "UPDATE t SET x = x + 10 RETURNING x",
            parameters: [],
            columns: ["x"]
        )
        #expect(throws: ReyloError.tooManyRows(query: "bump.sql")) {
            try queue.write { db throws in
                try update.fetchAtMostOne(db, arguments: []) { try $0.integer(0) }
            }
        }
        #expect(
            try queue.read { try Int64.fetchAll($0, sql: "SELECT x FROM t ORDER BY x") } == [1, 2]
        )
    }
}
