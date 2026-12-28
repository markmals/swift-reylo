DELETE FROM notes
WHERE owner_id = :owner_id AND id = :id
RETURNING id;
