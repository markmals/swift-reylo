internal import Foundation
internal import GRDBSQLite

/// A disposable SQLite database that holds the target's schema, for Reylo to read and for this
/// machine's SQLite to prepare each query against.
///
/// It is built from the schema files alone, in a scratch directory the build owns, so generation
/// never touches an app's real database.
final class SchemaDatabase {
    /// The version of the SQLite library this process links, which is the one GRDB uses.
    static var sqliteVersion: String { String(cString: sqlite3_libversion()) }

    private let handle: OpaquePointer

    /// Creates an empty database file at `path`, replacing any earlier one.
    init(path: String) throws(Diagnostics) {
        for suffix in ["", "-journal", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: path + suffix)
        }
        var handle: OpaquePointer?
        let code = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard code == SQLITE_OK, let handle else {
            sqlite3_close_v2(handle)
            throw Diagnostics("cannot create the scratch schema database at \(path)")
        }
        self.handle = handle
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    /// Runs each statement of a schema file in order.
    ///
    /// - Throws: The first statement SQLite rejects, located in `file`.
    func apply(_ file: URL) throws(Diagnostics) {
        guard let data = FileManager.default.contents(atPath: file.path) else {
            throw Diagnostics("cannot read the schema file", file: file.path)
        }
        guard String(data: data, encoding: .utf8) != nil else {
            throw Diagnostics("the schema file is not UTF-8", file: file.path)
        }
        let text = [UInt8](data) + [0]
        let failure = text.withUnsafeBufferPointer { bytes in
            bytes.withMemoryRebound(to: CChar.self) { sql in run(sql, file: file.path, text: data) }
        }
        if let failure {
            throw Diagnostics([failure])
        }
    }

    /// Prepares a query's rewritten SQL with this machine's SQLite and compares the placeholders
    /// and columns with Reylo's analysis.
    ///
    /// Reylo analyzes with its own SQLite; this catches SQL that the SQLite GRDB links cannot run.
    func check(_ plan: QueryPlan) -> Diagnostic? {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, plan.sql, -1, &statement, nil) == SQLITE_OK,
            let statement
        else {
            return Diagnostic(
                "SQLite \(Self.sqliteVersion), which GRDB uses on this machine, cannot prepare "
                    + "the statement: \(String(cString: sqlite3_errmsg(handle)))",
                file: plan.path
            )
        }
        let placeholders = Int(sqlite3_bind_parameter_count(statement))
        let columns = (0..<sqlite3_column_count(statement)).map {
            String(cString: sqlite3_column_name(statement, $0))
        }
        guard placeholders == plan.bindOrder.count, columns == plan.columns.map(\.sqlName) else {
            return Diagnostic(
                "SQLite \(Self.sqliteVersion), which GRDB uses on this machine, prepares "
                    + "\(placeholders) placeholders and the columns \(columns); Reylo analyzed "
                    + "\(plan.bindOrder.count) and \(plan.columns.map(\.sqlName))",
                file: plan.path
            )
        }
        return nil
    }

    private func run(_ sql: UnsafeBufferPointer<CChar>, file: String, text: Data) -> Diagnostic? {
        guard let base = sql.baseAddress else { return nil }
        var offset = 0
        while offset < sql.count - 1 {
            var statement: OpaquePointer?
            var tail: UnsafePointer<CChar>?
            let code = sqlite3_prepare_v2(handle, base + offset, -1, &statement, &tail)
            defer { sqlite3_finalize(statement) }
            let start = offset + leadingSpace(sql, from: offset)
            guard code == SQLITE_OK else {
                let within = Int(sqlite3_error_offset(handle))
                return located(within >= 0 ? offset + within : start, in: text, file: file)
            }
            // Only whitespace or comments remain.
            guard let statement, let tail else { return nil }
            var step = sqlite3_step(statement)
            while step == SQLITE_ROW {
                step = sqlite3_step(statement)
            }
            guard step == SQLITE_DONE else {
                return located(start, in: text, file: file)
            }
            offset = tail - base
        }
        return nil
    }

    private func leadingSpace(_ sql: UnsafeBufferPointer<CChar>, from offset: Int) -> Int {
        var count = 0
        while offset + count < sql.count,
            [CChar(0x20), 0x09, 0x0A, 0x0D].contains(sql[offset + count])
        {
            count += 1
        }
        return count
    }

    private func located(_ offset: Int, in text: Data, file: String) -> Diagnostic {
        let before = text.prefix(offset)
        let line = before.count(where: { $0 == 0x0A }) + 1
        let lineStart = before.lastIndex(of: 0x0A).map { $0 + 1 } ?? text.startIndex
        return Diagnostic(
            String(cString: sqlite3_errmsg(handle)),
            file: file,
            line: line,
            column: offset - (lineStart - text.startIndex) + 1
        )
    }
}
