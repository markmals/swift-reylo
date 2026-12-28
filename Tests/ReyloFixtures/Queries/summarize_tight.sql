SELECT count(*) AS total,
    sum(count) AS sum_count,
    avg(ratio) AS mean_ratio,
    max(label) AS last_label,
    count(*) > 0 AS has_rows
FROM tight;
