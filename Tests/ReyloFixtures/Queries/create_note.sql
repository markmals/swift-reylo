INSERT INTO notes (id, owner_id, title, body, created_at, updated_at)
VALUES (:id, :owner_id, :title, :body, :now::integer, :now::integer)
RETURNING id, title, body, created_at, updated_at;
