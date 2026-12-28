public import Foundation
public import GRDB

/// A stored note, as the app sees it.
public struct Note: Sendable, Hashable, Identifiable {
    /// The note's identifier.
    public let id: String
    /// The note's title.
    public let title: String
    /// The note's body.
    public let body: String
    /// When the note was created, to the millisecond.
    public let createdAt: Date
    /// When the note last changed, to the millisecond.
    public let updatedAt: Date
}

/// A problem with what the database holds, found while reading it.
public enum NoteStoreError: Error, Hashable, Sendable {
    /// A row has a NULL `id`, which the schema's `TEXT PRIMARY KEY` admits but a note cannot have.
    case missingID
}

/// Each user's notes, read and written with the queries generated from `Queries/`.
///
/// GRDB owns the connection: the store runs each operation in one `write` or `read`, so it gets
/// GRDB's transactions, and observers of the database see its changes as any other.
public struct NoteStore: Sendable {
    private let database: any DatabaseWriter

    /// Creates a store over a database that ``migrator()`` has migrated.
    public init(database: any DatabaseWriter) {
        self.database = database
    }

    /// The app's migrations: one per file of `Schema/`, the same files the queries were generated
    /// from.
    public static func migrator() throws -> DatabaseMigrator {
        guard let schema = Bundle.module.url(forResource: "Schema", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let files = try FileManager.default.contentsOfDirectory(
            at: schema,
            includingPropertiesForKeys: nil
        )
        var migrator = DatabaseMigrator()
        for file in files.filter({ $0.pathExtension == "sql" }).sorted(by: { $0.path < $1.path }) {
            let sql = try String(contentsOf: file, encoding: .utf8)
            migrator.registerMigration(file.deletingPathExtension().lastPathComponent) { db in
                try db.execute(sql: sql)
            }
        }
        return migrator
    }

    /// Stores a new note.
    public func create(_ draft: NoteDraft, owner: String, id: String, at date: Date) throws -> Note
    {
        try database.write { db in
            try Note(
                CreateNote.run(db, .init(draft, id: id, ownerId: owner, now: date.milliseconds))
            )
        }
    }

    /// The owner's note with this identifier, if there is one.
    public func note(_ id: String, owner: String) throws -> Note? {
        try database.read { db in
            try GetNote.run(db, .init(ownerId: owner, id: id)).map(Note.init)
        }
    }

    /// Applies changes to the owner's note, returning it as stored, or `nil` if there is none.
    public func update(
        _ id: String,
        owner: String,
        changes: NoteChanges,
        at date: Date
    ) throws -> Note? {
        try database.write { db in
            try UpdateNote.run(db, .init(changes, id: id, ownerId: owner, now: date.milliseconds))
                .map(Note.init)
        }
    }

    /// Up to `limit` of the owner's notes, newest identifier first, after `before` if given.
    public func notes(owner: String, before: String? = nil, limit: Int) throws -> [Note] {
        try database.read { db in
            let size = Int64(limit)
            let rows =
                if let before {
                    try ListNotesBefore.run(
                        db,
                        .init(ownerId: owner, beforeId: before, pageSize: size)
                    )
                    .map { try Note(id: $0.id, $0.title, $0.body, $0.createdAt, $0.updatedAt) }
                } else {
                    try ListNotes.run(db, .init(ownerId: owner, pageSize: size))
                        .map { try Note(id: $0.id, $0.title, $0.body, $0.createdAt, $0.updatedAt) }
                }
            return rows
        }
    }

    /// Deletes the owner's note, returning whether there was one.
    public func delete(_ id: String, owner: String) throws -> Bool {
        try database.write { db in
            try DeleteNote.run(db, .init(ownerId: owner, id: id)) != nil
        }
    }
}

extension Note {
    /// A row whose `id` the query's `WHERE id = :id` already proved non-NULL.
    fileprivate init(_ row: GetNote.Row) {
        self.init(
            id: row.id,
            title: row.title,
            body: row.body,
            createdAt: Date(milliseconds: row.createdAt),
            updatedAt: Date(milliseconds: row.updatedAt)
        )
    }

    fileprivate init(_ row: CreateNote.Row) throws {
        try self.init(id: row.id, row.title, row.body, row.createdAt, row.updatedAt)
    }

    fileprivate init(_ row: UpdateNote.Row) throws {
        try self.init(id: row.id, row.title, row.body, row.createdAt, row.updatedAt)
    }

    /// A row whose `id` may be NULL, which the app refuses rather than inventing one.
    fileprivate init(
        id: String?,
        _ title: String,
        _ body: String,
        _ createdAt: Int64,
        _ updatedAt: Int64
    ) throws {
        guard let id else { throw NoteStoreError.missingID }
        self.init(
            id: id,
            title: title,
            body: body,
            createdAt: Date(milliseconds: createdAt),
            updatedAt: Date(milliseconds: updatedAt)
        )
    }
}

extension Date {
    fileprivate init(milliseconds: Int64) {
        self.init(timeIntervalSince1970: Double(milliseconds) / 1_000)
    }

    fileprivate var milliseconds: Int64 {
        Int64((timeIntervalSince1970 * 1_000).rounded())
    }
}
