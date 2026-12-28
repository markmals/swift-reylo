# ``Reylo``

Run SQL that Reylo analyzed at build time through GRDB, with the checks its analysis promises.

## Overview

`ReyloPlugin` reads a target's `.sql` files, has [Reylo](https://reylo.dev) infer each query's parameter and column types, nullability, and row count against the target's own schema, and generates Swift that calls this module. Each generated query holds a `ReyloQuery` and decodes its rows through a `ReyloRow`:

```swift
let note: GetNote.Row? = try dbQueue.read { db in
    try GetNote.run(db, .init(ownerId: "alice", id: "n1"))
}
```

GRDB stays in charge of connections, transactions, concurrency, and observation: every query runs in the `Database` GRDB passes to `read` or `write`. This module adds only the checks the analysis implies. A query confirms that SQLite prepares the columns Reylo analyzed, enforces the row count its cardinality allows, and reads each value only from the storage class its Swift type admits, so a non-`STRICT` table holding a blob in a `TEXT` column, or ill-formed UTF-8, throws a ``ReyloError`` rather than converting the value or trapping.

## Topics

### Running queries

- ``ReyloQuery``
- ``ReyloRow``

### Errors

- ``ReyloError``
- ``SQLiteStorageClass``
