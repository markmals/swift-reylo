public import Foundation
internal import GRDB
internal import GRDBSQLite

/// The row a ``ReyloQuery`` is on, read one column at a time.
///
/// Each method reads the value SQLite holds, checks its storage class, and converts nothing: a
/// non-`STRICT` table can store text in an `INTEGER` column or a blob in a `TEXT` one, and such a
/// value throws ``ReyloError/storageMismatch(query:column:expected:actual:)`` instead of becoming
/// something else. Text must be valid UTF-8, and it keeps any NUL characters it holds.
///
/// A `ReyloRow` reads SQLite's memory for the current row in place, so it exists only inside the
/// closure a query passes it to. It cannot be copied, and the closure cannot keep it.
public struct ReyloRow: ~Copyable {
    private let query: ReyloQuery
    private let statement: SQLiteStatement

    init(query: ReyloQuery, statement: SQLiteStatement) {
        self.query = query
        self.statement = statement
    }

    /// Reads a column that holds text and is never NULL.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: The text.
    /// - Throws: ``ReyloError`` when the value is not text or is not valid UTF-8.
    public func text(_ column: Int) throws -> String {
        try required(column, .text, optionalText(column))
    }

    /// Reads a column that holds text or NULL.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: The text, or `nil` for NULL.
    /// - Throws: ``ReyloError`` when the value is neither text nor NULL, or is not valid UTF-8.
    public func optionalText(_ column: Int) throws -> String? {
        let index = position(column)
        switch sqlite3_column_type(statement, index) {
        case SQLITE_NULL:
            return nil
        case SQLITE_TEXT:
            // SQLite documents this order: the pointer first, then its length.
            let bytes = sqlite3_column_text(statement, index)
            let count = Int(sqlite3_column_bytes(statement, index))
            guard let bytes else {
                try checkMemory()
                return ""
            }
            let utf8 = UnsafeBufferPointer(start: bytes, count: count)
            // Decoding repairs ill-formed UTF-8, so the text is valid only if nothing changed.
            let text = String(decoding: utf8, as: UTF8.self)
            guard text.utf8.elementsEqual(utf8) else {
                throw ReyloError.invalidUTF8(query: query.name, column: query.columns[column])
            }
            return text
        case let type:
            throw mismatch(column, expected: .text, actual: type)
        }
    }

    /// Reads a column that holds an integer and is never NULL.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: The integer.
    /// - Throws: ``ReyloError`` when the value is not an integer.
    public func integer(_ column: Int) throws -> Int64 {
        try required(column, .integer, optionalInteger(column))
    }

    /// Reads a column that holds an integer or NULL.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: The integer, or `nil` for NULL.
    /// - Throws: ``ReyloError`` when the value is neither an integer nor NULL.
    public func optionalInteger(_ column: Int) throws -> Int64? {
        let index = position(column)
        switch sqlite3_column_type(statement, index) {
        case SQLITE_NULL: return nil
        case SQLITE_INTEGER: return sqlite3_column_int64(statement, index)
        case let type: throw mismatch(column, expected: .integer, actual: type)
        }
    }

    /// Reads a column that holds a floating-point number and is never NULL.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: The number.
    /// - Throws: ``ReyloError`` when the value is not a real number.
    public func real(_ column: Int) throws -> Double {
        try required(column, .real, optionalReal(column))
    }

    /// Reads a column that holds a floating-point number or NULL.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: The number, or `nil` for NULL.
    /// - Throws: ``ReyloError`` when the value is neither a real number nor NULL.
    public func optionalReal(_ column: Int) throws -> Double? {
        let index = position(column)
        switch sqlite3_column_type(statement, index) {
        case SQLITE_NULL: return nil
        case SQLITE_FLOAT: return sqlite3_column_double(statement, index)
        case let type: throw mismatch(column, expected: .real, actual: type)
        }
    }

    /// Reads a column that holds a blob and is never NULL.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: The bytes, copied out of SQLite's memory.
    /// - Throws: ``ReyloError`` when the value is not a blob.
    public func blob(_ column: Int) throws -> Data {
        try required(column, .blob, optionalBlob(column))
    }

    /// Reads a column that holds a blob or NULL.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: The bytes, copied out of SQLite's memory, or `nil` for NULL.
    /// - Throws: ``ReyloError`` when the value is neither a blob nor NULL.
    public func optionalBlob(_ column: Int) throws -> Data? {
        let index = position(column)
        switch sqlite3_column_type(statement, index) {
        case SQLITE_NULL:
            return nil
        case SQLITE_BLOB:
            let bytes = sqlite3_column_blob(statement, index)
            let count = Int(sqlite3_column_bytes(statement, index))
            // SQLite returns no pointer for an empty blob.
            guard let bytes else {
                try checkMemory()
                return Data()
            }
            return Data(bytes: bytes, count: count)
        case let type:
            throw mismatch(column, expected: .blob, actual: type)
        }
    }

    /// Reads a column that holds a truth value and is never NULL.
    ///
    /// SQLite stores a truth value as the integer 0 or 1.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: `false` for 0 and `true` for 1.
    /// - Throws: ``ReyloError`` when the value is not the integer 0 or 1.
    public func boolean(_ column: Int) throws -> Bool {
        try required(column, .integer, optionalBoolean(column))
    }

    /// Reads a column that holds a truth value or NULL.
    ///
    /// SQLite stores a truth value as the integer 0 or 1.
    ///
    /// - Parameter column: The column's zero-based position in ``ReyloQuery/columns``.
    /// - Returns: `false` for 0, `true` for 1, or `nil` for NULL.
    /// - Throws: ``ReyloError`` when the value is neither the integer 0 or 1 nor NULL.
    public func optionalBoolean(_ column: Int) throws -> Bool? {
        switch try optionalInteger(column) {
        case nil: return nil
        case 0: return false
        case 1: return true
        case let value?:
            throw ReyloError.invalidBoolean(
                query: query.name,
                column: query.columns[column],
                value: value
            )
        }
    }

    private func position(_ column: Int) -> CInt {
        precondition(
            query.columns.indices.contains(column),
            "\(query.name) has \(query.columns.count) columns, so it has no column \(column)"
        )
        return CInt(column)
    }

    private func required<Value>(
        _ column: Int,
        _ expected: SQLiteStorageClass,
        _ value: Value?
    ) throws -> Value {
        guard let value else {
            throw ReyloError.storageMismatch(
                query: query.name,
                column: query.columns[column],
                expected: expected,
                actual: .null
            )
        }
        return value
    }

    private func mismatch(
        _ column: Int,
        expected: SQLiteStorageClass,
        actual type: CInt
    ) -> ReyloError {
        .storageMismatch(
            query: query.name,
            column: query.columns[column],
            expected: expected,
            actual: SQLiteStorageClass(type)
        )
    }

    /// A NULL pointer for a non-empty value means SQLite ran out of memory converting it.
    private func checkMemory() throws {
        let code = sqlite3_errcode(sqlite3_db_handle(statement))
        if code == SQLITE_NOMEM {
            throw DatabaseError(resultCode: .SQLITE_NOMEM)
        }
    }
}

extension SQLiteStorageClass {
    fileprivate init(_ type: CInt) {
        switch type {
        case SQLITE_INTEGER: self = .integer
        case SQLITE_FLOAT: self = .real
        case SQLITE_TEXT: self = .text
        case SQLITE_BLOB: self = .blob
        default: self = .null
        }
    }
}
