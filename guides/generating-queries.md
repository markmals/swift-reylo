---
id: guide.generating-queries
title: Generating queries with ReyloPlugin
---

# Generating queries with ReyloPlugin

`ReyloPlugin` turns a target's `.sql` files into Swift at build time. This guide covers how to set a target up, what the generated code looks like, how each SQLite type maps to Swift, and what fails the build or a query at runtime. [`Consumer/`](../Consumer) is a working example; [`Sources/Reylo/`](../Sources/Reylo) is the runtime the generated code calls.

## Setting up a target

The target depends on the `Reylo` product of swift-reylo and the `GRDB` product of GRDB.swift, applies `ReyloPlugin`, and holds a `reylo.json` in its directory:

```json
{
    "schema": ["Schema"],
    "queries": ["Queries"],
    "access": "internal"
}
```

| Key       | Meaning                                                                                                                                                                                                                 |
| --------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `schema`  | The SQL that builds the schema, run in the order listed against an empty SQLite database. Migrations, or a single schema file. May be empty.                                                                            |
| `queries` | The query files, one statement each. Each file becomes one Swift type.                                                                                                                                                  |
| `access`  | `internal` (the default), `package`, or `public`: the access level of every generated declaration and of the generated file's imports. Use `public` when the target is a library whose API exposes the generated types. |

Each path is relative to the target's directory and names a `.sql` file or a directory, whose `.sql` files count recursively, in path order. A path may leave the target, so SQL a server also runs can stay where the server keeps it. Any other key is an error.

SwiftPM warns about files in a target that nothing compiles or copies. Exclude the query directory (`exclude: ["Queries"]`); the plugin reads it from disk anyway. To run the same migrations at runtime, copy the schema directory as a resource and register each file with GRDB's `DatabaseMigrator`, as `Consumer/Sources/NotesStore/NoteStore.swift` does, so the schema the queries were generated from and the one the app runs are the same files.

## What a build does

For each build that needs it, the plugin's one command runs `ReyloCodegen`, which:

1. Creates a scratch SQLite database in the plugin's work directory and runs the schema files into it, one statement at a time, with the SQLite GRDB links.
2. Runs the pinned `reylo` engine (`reylo generate <queries> --url sqlite:schema.sqlite -- ReyloCodegen respond …`) with a configuration of its own, so a project's `.reylo.yaml` and `.env` files never affect the analysis. Reylo sends its analysis to `ReyloCodegen respond` as one JSON-RPC request.
3. Checks the request against what this generator was written for, prepares each rewritten statement with the SQLite GRDB links, and writes `ReyloQueries.swift` to the work directory for the target to compile. The file is rewritten only when its contents change.

The command's inputs are `reylo.json`, every schema and query file, the generator, and the engine; its output is `ReyloQueries.swift`. Editing any input regenerates the file, adding a file to a listed directory is picked up on the next build, and a build with no changes runs nothing. The command reads no database but the scratch one, makes no network connection (SwiftPM's sandbox forbids it), and writes nothing into the target's sources.

## The generated code

Each query file becomes a caseless enum named after the file: `create_note.sql` and `create-note.sql` both become `CreateNote`. Inside it:

- `Params`, when the statement has parameters: one stored property per parameter, in order of first use, named after it (`:owner_id` → `ownerId`). A parameter the SQL uses twice, like `:now` in `VALUES (…, :now::integer, :now::integer)`, is one property bound at both placeholders.
- `Row`, when the statement returns rows: one stored property per column, named after it (`created_at` → `createdAt`).
- `query`, the `ReyloQuery` holding the SQL as Reylo rewrote it, with one `?` per placeholder, and its parameter and column names.
- `run(_ db: GRDB.Database, _ params: Params) throws`, returning what Reylo's inferred cardinality says:

| Reylo cardinality | `run` returns | At runtime                                                    |
| ----------------- | ------------- | ------------------------------------------------------------- |
| `one`             | `Row`         | No row throws `ReyloError.noRow`; a second row `tooManyRows`. |
| `at_most_one`     | `Row?`        | No row is `nil`; a second row throws `tooManyRows`.           |
| `many`            | `[Row]`       | Every row, in order.                                          |
| `none`            | nothing       | A statement that would return rows throws `columnMismatch`.   |

A statement without parameters takes only `db`. `Params` and `Row` are `Sendable` and `Hashable` and have memberwise initializers, so a test or a preview can build a `Row`. Types the generated code uses are module-qualified (`Swift.String`, `GRDB.Database`), so a type in your module named `Database` or `Row` cannot shadow them.

`run` uses the connection it is given: call it inside GRDB's `read` or `write`, and the query takes part in that transaction. A write in a `read` fails as GRDB fails any write there.

## Types

Reylo describes each value with [Reylo Type Defs](https://reylo.dev/docs/typedefs). A `STRICT` table's column has the type of its storage class. A column of any other table is a union of every storage class its affinity admits, labeled with its declared type; the generator picks the Swift type from the declared type, as Reylo's own Rust mapping does, and the runtime refuses the union's other members instead of converting them.

| Reylo type, or declared type outside `STRICT`                | Swift type        | Storage class read |
| ------------------------------------------------------------ | ----------------- | ------------------ |
| `string` (UTF-8); `TEXT`, `VARCHAR`, any with CHAR/CLOB/TEXT | `String`          | TEXT, valid UTF-8  |
| `integer` up to 64 bits; any declared type with INT          | `Int64`           | INTEGER            |
| `float` up to a double; `REAL`, `FLOAT`, `DOUBLE`            | `Double`          | REAL               |
| `bytes`; `BLOB`                                              | `Foundation.Data` | BLOB               |
| `boolean` (comparisons, `EXISTS`); `BOOLEAN`, `BOOL`         | `Bool`            | INTEGER 0 or 1     |
| `literal` or `enum`                                          | its base type     | as its base type   |

A slot Reylo marks nullable is optional in Swift. Anything else fails the build with a message that names the slot and how to cast it: `unknown` (a `json_extract`, an `ANY` column, an untyped `:param`), `json`, `decimal`, dates, a `NUMERIC`, `DECIMAL`, or `DATE` column outside `STRICT` (SQLite may store an integer, a real, or text there), an unsigned 64-bit integer, or text in another encoding. Write `:flag::integer` for a parameter or `cast(x as integer) as x` for a column.

SQLite has no boolean storage class, so a `BOOLEAN` column's parameter is `NUMERIC` and needs `:flag::integer`; it then binds an `Int64`.

## What fails the build

Each problem prints as `file:line:column: error: message`, which Xcode and SwiftPM attach to the file, and every problem in the run is reported at once.

- **Invalid SQL** in a query: Reylo's own message, located where Reylo locates it, with the SQL it quotes.
- **An invalid schema statement**: SQLite's message, located at the token SQLite points to.
- **SQL the build machine's SQLite cannot prepare**, or prepares with other placeholders or columns than Reylo analyzed.
- **An unsupported type**, as above.
- **A name** that is not a plain Swift identifier (`"Weird Name"`, `2x`) or is a Swift keyword (`class`, `default`): alias the column with `AS` or rename the parameter or file.
- **Two files that become one type**, or two columns or parameters that become one property (`owner_id` and `ownerId`).
- **A file with no statement**, or a missing or malformed `reylo.json`, or a target that lacks the `Reylo` dependency.
- **Anything the preview protocol sends that this generator was not written for**: a Reylo version other than the pinned one, another `$schema` for the type definitions, an unknown type kind or field, binding by name, an unknown cardinality or statement kind, an optional parameter, or placeholders that do not reassemble the analyzed SQL.

## What fails at runtime

Generated code throws `ReyloError`, never traps, for each way the database breaks the analysis:

| Error                  | When                                                                                                                                     |
| ---------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| `columnMismatch`       | SQLite prepares the statement with other columns, as when the database's schema drifted from the files (a new column under `SELECT *`).  |
| `storageMismatch`      | A value of another storage class: a blob in a `TEXT` column, a real or text in an `INTEGER` one, or NULL where Reylo inferred none.      |
| `invalidUTF8`          | Text that is not valid UTF-8. Text keeps embedded NUL characters; it is never cut at the first.                                          |
| `invalidBoolean`       | An integer other than 0 or 1 where a `Bool` is read.                                                                                     |
| `noRow`, `tooManyRows` | A row count the cardinality rules out. A write that returns too many rows has already run; throwing out of GRDB's `write` rolls it back. |
| `notANumber`           | A `Double` argument that is NaN, which SQLite would store as NULL.                                                                       |

GRDB's own `DatabaseError` reports everything SQLite itself refuses, such as a constraint violation.

`ReyloRow`, the value a decode closure reads, points into SQLite's memory for the current row. It is non-copyable and passed borrowed, so it cannot outlive the closure, and every value it returns is copied out.

## Limits

- SQLite only, through GRDB. The engine runs on macOS (arm64, x86_64) and Linux with glibc (aarch64, x86_64); Windows and musl hosts are not packaged.
- An Xcode app target (outside a Swift package) cannot apply the plugin; put the queries in a package target the app depends on.
- The build machine's SQLite checks each query, not the SQLite of an older device. A query that uses a function newer than the deployment target's SQLite builds and then fails on that device with GRDB's `DatabaseError`.
- Reylo's analysis is optimistic outside `STRICT` tables, as [its SQLite limits](https://reylo.dev/docs/sqlite#limits) describe; the runtime checks catch what it cannot promise.
- Only the type kinds above map to Swift; JSON SQLite builds, dates, and decimals need a cast for now.

## Upgrading Reylo

The generator reads one Reylo release's preview protocol. To move to another:

1. Read Reylo's [protocol](https://reylo.dev/docs/protocol) and [type definitions](https://reylo.dev/docs/typedefs) for changes, and update `GenerateRequest.swift`, `QueryPlan.swift`, and `ValueType.swift` to match.
2. In `Engine/reylo-engine.json`, set the version and each asset's URL and SHA-256 from the release's `SHA256SUMS`, and each executable's and notice's SHA-256 after extracting them; set `ReyloEngine.version` to the same version.
3. Run `mise run engine`, then capture a new `Tests/ReyloCodegenTests/Requests/fixtures.json` and run `mise run check`.
