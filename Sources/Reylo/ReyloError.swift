/// A way a statement or its results broke the promises of Reylo's analysis.
///
/// Each case names the query by its file, so a failure points at the SQL that caused it.
public enum ReyloError: Error, Hashable, Sendable {
    /// SQLite prepared the statement with other columns than the analysis found.
    ///
    /// The database's schema no longer matches the one the query was generated from.
    case columnMismatch(query: String, expected: [String], actual: [String])

    /// A column holds a value of a storage class its Swift type does not admit.
    ///
    /// Outside a `STRICT` table SQLite stores any value in any column, so a `TEXT` column can hold
    /// a blob and an `INTEGER` column a real number or text. A NULL in a column the analysis
    /// found never NULL also lands here, with ``SQLiteStorageClass/null`` as `actual`.
    case storageMismatch(
        query: String,
        column: String,
        expected: SQLiteStorageClass,
        actual: SQLiteStorageClass
    )

    /// A column holds text that is not valid UTF-8.
    case invalidUTF8(query: String, column: String)

    /// A column of truth values holds an integer other than 0 or 1.
    case invalidBoolean(query: String, column: String, value: Int64)

    /// A statement that returns exactly one row returned none.
    case noRow(query: String)

    /// A statement that returns at most one row returned more.
    case tooManyRows(query: String)

    /// A floating-point argument is NaN, which SQLite would store as NULL.
    case notANumber(query: String, parameter: String)
}

extension ReyloError: CustomStringConvertible {
    /// A sentence that names the query and what went wrong.
    public var description: String {
        switch self {
        case .columnMismatch(let query, let expected, let actual):
            "\(query): SQLite prepares the columns \(actual), not the analyzed \(expected)"
        case .storageMismatch(let query, let column, let expected, let actual):
            "\(query): column \(column) holds \(actual.rawValue), not \(expected.rawValue)"
        case .invalidUTF8(let query, let column):
            "\(query): column \(column) holds text that is not valid UTF-8"
        case .invalidBoolean(let query, let column, let value):
            "\(query): column \(column) holds \(value), which is neither 0 nor 1"
        case .noRow(let query):
            "\(query) returned no row, and it returns exactly one"
        case .tooManyRows(let query):
            "\(query) returned more than one row"
        case .notANumber(let query, let parameter):
            "\(query): parameter \(parameter) is NaN, which SQLite stores as NULL"
        }
    }
}

/// The kind of value SQLite holds in one column of one row.
public enum SQLiteStorageClass: String, Hashable, Sendable {
    /// No value.
    case null
    /// A 64-bit signed integer.
    case integer
    /// A 64-bit IEEE 754 floating-point number.
    case real
    /// Text in the database's encoding.
    case text
    /// Bytes, stored as given.
    case blob
}
