UPDATE notes
SET title = coalesce(:title::nullable(text), title),
    body = coalesce(:body::nullable(text), body),
    updated_at = :now::integer
WHERE owner_id = :owner_id AND id = :id
RETURNING id, title, body, created_at, updated_at;
