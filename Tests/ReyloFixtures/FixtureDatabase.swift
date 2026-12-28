internal import Foundation
public import GRDB

/// Databases for the tests, migrated from the same schema files `ReyloPlugin` analyzed.
public enum FixtureDatabase {
    /// A migrator with one migration per file in `Schema/`, in file name order.
    ///
    /// The files ship as resources, so the schema the queries were generated from and the schema
    /// the tests run against are the same bytes.
    public static func migrator() throws -> DatabaseMigrator {
        guard
            let directory = Bundle.module.url(forResource: "Schema", withExtension: nil),
            let files = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            )
        else { throw CocoaError(.fileNoSuchFile) }
        var migrator = DatabaseMigrator()
        for file in files.filter({ $0.pathExtension == "sql" }).sorted(by: { $0.path < $1.path }) {
            let sql = try String(contentsOf: file, encoding: .utf8)
            migrator.registerMigration(file.deletingPathExtension().lastPathComponent) { db in
                try db.execute(sql: sql)
            }
        }
        return migrator
    }

    /// An in-memory database with the whole schema and two users, `alice` and `bob`.
    public static func make() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try migrator().migrate(queue)
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO "user" (id, name, email, created_at, updated_at)
                    VALUES ('alice', 'Alice', 'alice@example.com', 0, 0),
                        ('bob', 'Bob', 'bob@example.com', 0, 0)
                    """
            )
        }
        return queue
    }
}
