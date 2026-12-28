/// A new note's content, checked against the app's rules before it reaches SQL.
///
/// These rules belong to the app, not to the schema: SQL only knows that a title is text. A
/// future OpenAPI layer can produce the same validated values and hand them to ``NoteStore``
/// without the SQL integration knowing about it.
public struct NoteDraft: Sendable, Hashable {
    /// At most this many Unicode scalars in a title.
    public static let titleLimit = 1_000
    /// At most this many Unicode scalars in a body.
    public static let bodyLimit = 100_000

    /// The title: not blank, at most ``titleLimit`` Unicode scalars.
    public let title: String
    /// The body: at most ``bodyLimit`` Unicode scalars, empty by default.
    public let body: String

    /// Validates a draft.
    ///
    /// - Throws: ``NoteInputError`` naming the first rule the input breaks.
    public init(title: String, body: String = "") throws(NoteInputError) {
        self.title = try NoteInputError.check(title: title)
        self.body = try NoteInputError.check(body: body)
    }
}

/// Changes to a note's content; a `nil` field stays as it is.
public struct NoteChanges: Sendable, Hashable {
    /// The new title, or `nil` to keep the current one.
    public let title: String?
    /// The new body, or `nil` to keep the current one.
    public let body: String?

    /// Validates the fields that change.
    ///
    /// - Throws: ``NoteInputError`` naming the first rule the input breaks.
    public init(title: String? = nil, body: String? = nil) throws(NoteInputError) {
        self.title = try title.map { title throws(NoteInputError) in
            try NoteInputError.check(title: title)
        }
        self.body = try body.map { body throws(NoteInputError) in
            try NoteInputError.check(body: body)
        }
    }
}

/// A rule a note's content breaks.
public enum NoteInputError: Error, Hashable, Sendable {
    /// The title has no character other than white space.
    case blankTitle
    /// The title has more Unicode scalars than the limit.
    case titleTooLong(limit: Int)
    /// The body has more Unicode scalars than the limit.
    case bodyTooLong(limit: Int)

    fileprivate static func check(title: String) throws(NoteInputError) -> String {
        guard title.unicodeScalars.contains(where: { !$0.properties.isWhitespace }) else {
            throw .blankTitle
        }
        guard title.unicodeScalars.count <= NoteDraft.titleLimit else {
            throw .titleTooLong(limit: NoteDraft.titleLimit)
        }
        return title
    }

    fileprivate static func check(body: String) throws(NoteInputError) -> String {
        guard body.unicodeScalars.count <= NoteDraft.bodyLimit else {
            throw .bodyTooLong(limit: NoteDraft.bodyLimit)
        }
        return body
    }
}
