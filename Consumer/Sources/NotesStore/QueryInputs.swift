// The seam between the app's validated input and the parameters Reylo inferred from the SQL.
// Both sides are checked by the compiler: renaming a column or adding a parameter in a `.sql`
// file changes the generated `Params`, and these initializers stop compiling until they follow.

extension CreateNote.Params {
    /// Binds a validated draft; the store supplies the identity, owner, and time.
    init(_ draft: NoteDraft, id: String, ownerId: String, now: Int64) {
        self.init(id: id, ownerId: ownerId, title: draft.title, body: draft.body, now: now)
    }
}

extension UpdateNote.Params {
    /// Binds validated changes; a `nil` field binds NULL, which the SQL's `coalesce` keeps.
    init(_ changes: NoteChanges, id: String, ownerId: String, now: Int64) {
        self.init(title: changes.title, body: changes.body, now: now, ownerId: ownerId, id: id)
    }
}
