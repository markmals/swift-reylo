public import GRDB

/// A SQL statement whose parameters and columns Reylo analyzed at build time.
///
/// Each query that `ReyloPlugin` generates holds one `ReyloQuery` and calls the method that
/// matches the row count Reylo inferred for it: ``fetchExactlyOne(_:arguments:row:)``,
/// ``fetchAtMostOne(_:arguments:row:)``, ``fetchAll(_:arguments:row:)``, or
/// ``execute(_:arguments:)``. Each method runs in the database connection it is given, so GRDB
/// keeps its transactions, isolation, and observation; a `ReyloQuery` adds only the checks the
/// analysis promised.
///
/// Before stepping, a query confirms that SQLite prepares the statement with the columns Reylo
/// analyzed, which catches a database whose schema no longer matches the one the code was
/// generated from. While stepping, it enforces the row count, and ``ReyloRow`` checks each value's
/// storage class.
public struct ReyloQuery: Sendable, Hashable {
    /// The file the statement came from, such as `get_note.sql`, which errors name.
    public let name: String

    /// The statement, with one `?` placeholder per argument.
    public let sql: String

    /// The parameter each placeholder binds, in placeholder order.
    ///
    /// A parameter the statement uses twice appears twice, so this array has exactly one entry
    /// per argument.
    public let parameters: [String]

    /// The names of the columns of each row, in order; empty for a statement that returns no rows.
    public let columns: [String]

    /// Creates a query from Reylo's analysis of one statement.
    ///
    /// - Parameters:
    ///   - name: The file the statement came from, which errors name.
    ///   - sql: The statement, with one `?` placeholder per argument.
    ///   - parameters: The parameter each placeholder binds, in placeholder order.
    ///   - columns: The names of the columns of each row, in order.
    public init(name: String, sql: String, parameters: [String], columns: [String]) {
        self.name = name
        self.sql = sql
        self.parameters = parameters
        self.columns = columns
    }

    /// Runs the statement and decodes its only row.
    ///
    /// - Parameters:
    ///   - db: The connection to run the statement in.
    ///   - arguments: One value per placeholder, in the order of ``parameters``; `nil` binds NULL.
    ///   - decode: Reads the row. It runs before the statement steps again.
    /// - Returns: The decoded row.
    /// - Throws: ``ReyloError/noRow(query:)`` or ``ReyloError/tooManyRows(query:)`` unless the
    ///   statement returns exactly one row, any other ``ReyloError`` the checks raise, or GRDB's
    ///   `DatabaseError`.
    public func fetchExactlyOne<Value>(
        _ db: Database,
        arguments: [(any DatabaseValueConvertible)?],
        row decode: (borrowing ReyloRow) throws -> Value
    ) throws -> Value {
        guard let value = try fetchAtMostOne(db, arguments: arguments, row: decode) else {
            throw ReyloError.noRow(query: name)
        }
        return value
    }

    /// Runs the statement and decodes its row, if it returns one.
    ///
    /// - Parameters:
    ///   - db: The connection to run the statement in.
    ///   - arguments: One value per placeholder, in the order of ``parameters``; `nil` binds NULL.
    ///   - decode: Reads the row. It runs before the statement steps again.
    /// - Returns: The decoded row, or `nil` when the statement returns none.
    /// - Throws: ``ReyloError/tooManyRows(query:)`` when the statement returns a second row, any
    ///   other ``ReyloError`` the checks raise, or GRDB's `DatabaseError`.
    public func fetchAtMostOne<Value>(
        _ db: Database,
        arguments: [(any DatabaseValueConvertible)?],
        row decode: (borrowing ReyloRow) throws -> Value
    ) throws -> Value? {
        try step(db, arguments: arguments, limit: 1, decode: decode).first
    }

    /// Runs the statement and decodes every row it returns.
    ///
    /// - Parameters:
    ///   - db: The connection to run the statement in.
    ///   - arguments: One value per placeholder, in the order of ``parameters``; `nil` binds NULL.
    ///   - decode: Reads one row. It runs once per row, before the statement steps again.
    /// - Returns: The decoded rows, in the order the statement returns them.
    /// - Throws: A ``ReyloError`` the checks raise, or GRDB's `DatabaseError`.
    public func fetchAll<Value>(
        _ db: Database,
        arguments: [(any DatabaseValueConvertible)?],
        row decode: (borrowing ReyloRow) throws -> Value
    ) throws -> [Value] {
        try step(db, arguments: arguments, limit: nil, decode: decode)
    }

    /// Runs a statement that returns no rows.
    ///
    /// - Parameters:
    ///   - db: The connection to run the statement in.
    ///   - arguments: One value per placeholder, in the order of ``parameters``; `nil` binds NULL.
    /// - Throws: ``ReyloError/columnMismatch(query:expected:actual:)`` when the statement would
    ///   return rows, any other ``ReyloError`` the checks raise, or GRDB's `DatabaseError`.
    public func execute(_ db: Database, arguments: [(any DatabaseValueConvertible)?]) throws {
        let statement = try prepare(db, arguments: arguments)
        try statement.execute(arguments: StatementArguments(arguments))
    }

    private func step<Value>(
        _ db: Database,
        arguments: [(any DatabaseValueConvertible)?],
        limit: Int?,
        decode: (borrowing ReyloRow) throws -> Value
    ) throws -> [Value] {
        let statement = try prepare(db, arguments: arguments)
        let cursor = try Row.fetchCursor(statement, arguments: StatementArguments(arguments))
        // The cursor steps `statement`; the reader sees each row only while the cursor holds it.
        let row = ReyloRow(query: self, statement: statement.sqliteStatement)
        var values: [Value] = []
        while try cursor.next() != nil {
            if let limit, values.count == limit {
                throw ReyloError.tooManyRows(query: name)
            }
            values.append(try decode(row))
        }
        return values
    }

    private func prepare(
        _ db: Database,
        arguments: [(any DatabaseValueConvertible)?]
    ) throws -> Statement {
        precondition(
            arguments.count == parameters.count,
            "\(name) binds \(parameters.count) arguments, not \(arguments.count)"
        )
        // SQLite stores NaN as NULL, which no parameter type admits.
        for (index, argument) in arguments.enumerated() {
            if let number = argument as? Double, number.isNaN {
                throw ReyloError.notANumber(query: name, parameter: parameters[index])
            }
        }
        let statement = try db.cachedStatement(sql: sql)
        let actual = statement.columnNames
        guard actual == columns else {
            throw ReyloError.columnMismatch(query: name, expected: columns, actual: actual)
        }
        return statement
    }
}
