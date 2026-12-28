SELECT id, title, body, created_at, updated_at
FROM notes
WHERE owner_id = :owner_id AND id = :id;
