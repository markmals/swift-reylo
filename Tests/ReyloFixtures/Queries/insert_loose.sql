-- SQLite has no boolean storage class, so `flag` binds the integer 0 or 1.
INSERT INTO loose (label, note, count, ratio, payload, flag, big, code)
VALUES (:label, :note, :count, :ratio, :payload, :flag::integer, :big, :code)
RETURNING id;
