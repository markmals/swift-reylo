SELECT id, title, body, created_at, updated_at
FROM notes
WHERE owner_id = :owner_id
ORDER BY id DESC
LIMIT :page_size::integer;
