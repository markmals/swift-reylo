# Changelog

Knope adds a section for each release of Reylo from the change files in `.changeset/`.

## 0.1.0 (2026-12-28)

### Features

#### Generate typed GRDB queries from SQL files with ReyloPlugin

Apply `ReyloPlugin` to a target and list its schema and query files in `reylo.json`: each build that changes them has Reylo 0.13.0 analyze the queries against the schema and generates `Params`, `Row`, and a throwing `run(db, params)` per query, returning `Row`, `Row?`, `[Row]`, or nothing as Reylo inferred. The `Reylo` runtime runs them through GRDB and checks each value's storage class, its UTF-8, and the row count. Invalid SQL, unsupported types, and naming collisions fail the build at their file and line. No npm, Node, or Reylo CLI is needed.

### Notes

* swift-reylo is published under the MIT License.
