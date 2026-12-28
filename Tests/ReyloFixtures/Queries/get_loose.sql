-- Every column of one row, so a test can store values SQLite accepts but the types do not.
SELECT id, label, note, count, ratio, payload, flag, big, code
FROM loose
WHERE id = :id;
