---
title: A Vision for swift-reylo
updated: 2026-12-27
---

# A Vision for swift-reylo

## Introduction

swift-reylo lets a Swift app keep its SQLite queries as plain `.sql` files and call them as typed Swift functions, without writing or maintaining the types by hand. At build time, [Reylo](https://reylo.dev) analyzes each query against the app's own schema and reports the type, nullability, and row count of every parameter and column; swift-reylo turns that analysis into Swift that runs on [GRDB](https://github.com/groue/GRDB.swift). The same `.sql` files can serve a TypeScript or Rust server through Reylo's other generators, so one set of queries has one set of inferred types everywhere it runs.

It is for Swift developers who already reach for GRDB and SQL, and who want the compiler to notice when a query and the code that calls it drift apart.

## Goals

- **No hand-maintained copies of inferred types.** The SQL and the schema are the only sources; every Swift type that describes a query is regenerated from them on each build that changes them.
- **The analysis holds at runtime.** What the generated code promises (a storage class, a non-NULL value, a row count), it checks while reading, and a value that breaks the promise is an error that names the query and column, never a trap or a silent conversion.
- **SQL structure stays apart from application rules.** Generated parameters describe what the SQL binds; validation of user input belongs to the app's domain types, which hand validated values to those parameters.
- **Nothing extra ships in an app.** The generator and the Reylo engine run on the build machine; an app links only the small runtime and GRDB.

## Minimum viable product

A Swift package that another package adds by URL and applies as a build tool plugin to one target. Given the target's migrations and query files, a build generates, for each query, `Params` and `Row` types and a throwing `run(db, params)` whose return type is `Row`, `Row?`, `[Row]`, or nothing, as Reylo inferred; it runs those queries through GRDB with storage-class, UTF-8, and row-count checks; and it fails with the file, line, and reason for invalid SQL, unsupported types, and naming collisions. It works without npm, Node, a global CLI, a network connection during the build, or a production database.

## Design principles

- **GRDB owns the database.** swift-reylo adds no connection, transaction, concurrency, or observation API: each `run` takes the `Database` GRDB hands to a `read` or `write`. It is not an ORM.
- **Refuse rather than guess.** Reylo's generator protocol is a preview; a version, field, or type the generator was not written for fails the build with a message, instead of being mapped approximately. The same holds at runtime for values the types do not admit.
- **Predictable names over clever ones.** `list_notes.sql` is `ListNotes`, `owner_id` is `ownerId`; a name these rules cannot express is a build error that asks for a rename or alias.
- **Reproducible builds.** The Reylo engine is a checksum-pinned upstream release vendored as a SwiftPM artifact bundle, and the generator reads only the files a target declares.

When principles conflict, correctness at runtime takes precedence over the convenience of the generated API.

## Beyond the minimum

- Mapping more Reylo types, such as JSON documents SQLite builds, dates stored as text, or enumerations from `CHECK` constraints, to richer Swift types.
- Generating validated input types from an OpenAPI description, as a separate project whose output feeds the generated parameters.
- Supporting Reylo's other dialects for Swift servers, which would need drivers other than GRDB.
- Publishing the engine as a release asset of this package, so the repository no longer carries the binaries.

## Non-goals

- An ORM or query builder — GRDB already provides records and a query interface; swift-reylo types hand-written SQL instead.
- Input validation in the generated code — validation rules belong to the app or to a contract such as OpenAPI, and mixing them into the SQL layer would tie the schema to one API's rules.
- Generating Swift from a live or production database — the schema comes from the target's own migration files, so builds stay hermetic and safe.

## Revision history

| Date       | Change               | Related proposal |
| ---------- | -------------------- | ---------------- |
| 2026-12-27 | Created this vision. | N/A              |
