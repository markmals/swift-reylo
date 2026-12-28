import Foundation
import GRDB
import NotesStore
import Testing

// These tests see only the consumer's public API: `swift-verify-consumer` runs them with
// `--disable-testable-imports`, so an `@testable import` here fails to compile. The queries
// `ReyloPlugin` generated stay internal to NotesStore; the app exposes domain types instead.
@Suite("swift-reylo as a dependency")
struct NoteStoreTests {
    let store: NoteStore
    let database: DatabaseQueue

    init() throws {
        database = try DatabaseQueue()
        try NoteStore.migrator().migrate(database)
        try database.write { db throws in
            try db.execute(
                sql: """
                    INSERT INTO "user" (id, name, email, created_at, updated_at)
                    VALUES ('alice', 'Alice', 'alice@example.com', 0, 0),
                        ('bob', 'Bob', 'bob@example.com', 0, 0)
                    """
            )
        }
        store = NoteStore(database: database)
    }

    @Test("Notes round-trip through the generated queries")
    func roundTrip() throws {
        let created = try store.create(
            NoteDraft(title: "First"),
            owner: "alice",
            id: "n1",
            at: Date(timeIntervalSince1970: 1)
        )
        #expect(
            created.title == "First" && created.body == "" && created.createdAt == created.updatedAt
        )
        #expect(try store.note("n1", owner: "alice") == created)

        let updated = try #require(
            try store.update(
                "n1",
                owner: "alice",
                changes: NoteChanges(body: "Body"),
                at: Date(timeIntervalSince1970: 2)
            )
        )
        #expect((updated.title, updated.body) == ("First", "Body"))
        #expect(updated.updatedAt == Date(timeIntervalSince1970: 2))

        _ = try store.create(NoteDraft(title: "Second"), owner: "alice", id: "n2", at: .now)
        #expect(try store.notes(owner: "alice", limit: 10).map(\.id) == ["n2", "n1"])
        #expect(try store.notes(owner: "alice", before: "n2", limit: 10).map(\.id) == ["n1"])
        #expect(try store.delete("n1", owner: "alice"))
        #expect(try store.note("n1", owner: "alice") == nil)
        #expect(try !store.delete("n1", owner: "alice"))
    }

    @Test("Another user's note is invisible to every query")
    func ownership() throws {
        _ = try store.create(NoteDraft(title: "Private"), owner: "alice", id: "n1", at: .now)
        #expect(try store.note("n1", owner: "bob") == nil)
        #expect(
            try store.update("n1", owner: "bob", changes: NoteChanges(title: "Mine"), at: .now)
                == nil
        )
        #expect(try !store.delete("n1", owner: "bob"))
        #expect(try store.notes(owner: "bob", limit: 10).isEmpty)
    }

    @Test(
        "The app's rules reject input before any SQL runs",
        arguments: [
            ("", "", NoteInputError.blankTitle),
            (" \n\t\u{3000}", "", .blankTitle),
            (String(repeating: "a", count: 1_001), "", .titleTooLong(limit: 1_000)),
            // The limit counts Unicode scalars: 501 é written as e and a combining accent is 1,002.
            (String(repeating: "e\u{301}", count: 501), "", .titleTooLong(limit: 1_000)),
            ("ok", String(repeating: "b", count: 100_001), .bodyTooLong(limit: 100_000)),
        ]
    )
    func validation(title: String, body: String, error: NoteInputError) {
        #expect(throws: error) { try NoteDraft(title: title, body: body) }
    }

    @Test("A change that omits a field keeps it; a blank title is still refused")
    func changes() throws {
        let changes = try NoteChanges()
        #expect(changes.title == nil && changes.body == nil)
        #expect(throws: NoteInputError.blankTitle) { try NoteChanges(title: "  ") }
        #expect(
            try NoteDraft(title: String(repeating: "\u{1d11e}", count: 1_000)).title.count == 1_000
        )
    }

    /// The schema's `id text PRIMARY KEY` admits NULL, so the generated row type says
    /// `String?`; the app decides that such a row is an error, rather than the library trapping
    /// or inventing an identifier.
    @Test("A row with a NULL id is the app's error to report")
    func nullID() throws {
        try database.write { db throws in
            try db.execute(
                sql: """
                    INSERT INTO notes (owner_id, title, body, created_at, updated_at)
                    VALUES ('alice', 'No id', '', 1, 1)
                    """
            )
        }
        #expect(throws: NoteStoreError.missingID) { try store.notes(owner: "alice", limit: 10) }
    }
}
