/// How SQL names become Swift names.
///
/// The rules are mechanical so a reader can predict every name: a query file `list_notes.sql`
/// (or `list-notes.sql`) becomes the type `ListNotes`, and a parameter or column `owner_id`
/// becomes the member `ownerId`. A name these rules cannot turn into a plain Swift identifier is a
/// build error that asks for a rename or an `AS` alias, never a silent mangling.
enum Naming {
    /// Words that cannot name a type, a property, or a parameter without backticks, or that
    /// would change meaning after a dot (`init`, `self`, `Type`).
    static let reserved: Set<String> = [
        "Any", "Protocol", "Self", "Type", "_", "actor", "as", "associatedtype", "await",
        "borrowing", "break", "case", "catch", "class", "consuming", "continue", "default",
        "defer", "deinit", "do", "else", "enum", "extension", "fallthrough", "false",
        "fileprivate", "for", "func", "guard", "if", "import", "in", "init", "inout", "internal",
        "is", "let", "nil", "operator", "precedencegroup", "private", "protocol", "public",
        "repeat", "rethrows", "return", "self", "static", "struct", "subscript", "super",
        "switch", "throw", "throws", "true", "try", "typealias", "var", "where", "while",
    ]

    /// Module names the generated file qualifies types with, which a query type must not shadow.
    static let modules: Set<String> = ["Foundation", "GRDB", "Reylo", "Swift"]

    /// `list_notes` or `list-notes` → `ListNotes`.
    static func typeName(fileStem stem: String) -> String? {
        guard let first = stem.unicodeScalars.first, isLetter(first),
            stem.unicodeScalars.allSatisfy({
                isLetter($0) || isDigit($0) || $0 == "_" || $0 == "-"
            })
        else { return nil }
        let name = stem.split(whereSeparator: { $0 == "_" || $0 == "-" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined()
        return reserved.contains(name) || modules.contains(name) ? nil : name
    }

    /// `owner_id` → `ownerId`; a lowerCamelCase name stays as it is.
    static func memberName(_ sqlName: String) -> String? {
        guard let first = sqlName.unicodeScalars.first, ("a"..."z").contains(first),
            sqlName.unicodeScalars.allSatisfy({ isLetter($0) || isDigit($0) || $0 == "_" })
        else { return nil }
        let words = sqlName.split(separator: "_")
        let name =
            String(words[0])
            + words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        return reserved.contains(name) ? nil : name
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar)
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("0"..."9").contains(scalar)
    }
}
