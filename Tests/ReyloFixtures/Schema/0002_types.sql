-- One column per Swift type, in a table SQLite does not enforce and in one it does.
CREATE TABLE loose (
    id INTEGER PRIMARY KEY,
    label TEXT NOT NULL,
    note TEXT,
    count INTEGER,
    ratio REAL,
    payload BLOB,
    flag BOOLEAN NOT NULL DEFAULT 0,
    big BIGINT,
    code VARCHAR(10)
);

CREATE TABLE tight (
    id INTEGER PRIMARY KEY,
    label TEXT NOT NULL,
    count INTEGER,
    ratio REAL,
    payload BLOB
) STRICT;
