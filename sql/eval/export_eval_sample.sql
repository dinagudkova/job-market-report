-- Step 1.5: picks the evaluation sample and prints it as CSV.
-- Pool: every posting with a role family (all families, also the ones not counted),
-- not a duplicate, with a description. Picks 100 postings, spread over
-- source group (Jobbörse / company boards) x text language (de / en) in proportion;
-- the first 30 in that order are "dev" (for writing the prompt), the rest "test".
-- The order is a hash of the posting key, so the same data gives the same sample.
--
-- Usage: docker compose exec -T postgres sh -c 'psql -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
--          < sql/eval/export_eval_sample.sql > samples/eval_sample.csv

WITH pool AS (
    SELECT p.posting_key, p.source, p.company, p.title, p.url, p.location_raw,
           r.role_family, p.description_text,
           CASE WHEN p.source = 'jobboerse' THEN 'jobboerse' ELSE 'company_boards' END AS source_group,
           CASE WHEN regexp_count(lower(p.description_text), '\m(und|der|die|das|wir|mit|für|ist|nicht|sie|du|ihre|deine)\M')
                   > regexp_count(lower(p.description_text), '\m(and|the|with|for|you|we|our|are|is|not|your)\M')
                THEN 'de' ELSE 'en' END AS text_language
    FROM core.postings p
    JOIN core.posting_roles r USING (posting_key)
    WHERE r.role_family IS NOT NULL
      AND p.duplicate_of IS NULL
      AND p.description_text IS NOT NULL
),
ranked AS (
    SELECT pool.*,
           row_number() OVER (PARTITION BY source_group, text_language ORDER BY md5(posting_key || 'eval-2026-12')) AS rn,
           count(*)     OVER (PARTITION BY source_group, text_language) AS n
    FROM pool
),
picked AS (
    SELECT ranked.*,
           row_number() OVER (ORDER BY (rn - 0.5) / n, md5(posting_key || 'eval-2026-12')) AS pick_order
    FROM ranked
)
SELECT pick_order,
       CASE WHEN pick_order <= 30 THEN 'dev' ELSE 'test' END AS split,
       posting_key, source, source_group, text_language, role_family,
       company, title, url, location_raw, description_text
FROM picked
WHERE pick_order <= 100
ORDER BY pick_order
\g (format=csv)
