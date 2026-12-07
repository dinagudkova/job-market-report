-- Checks for core.postings (step 1.3). Read-only: run after sql/init/03_core_postings.sql.
\pset pager off

\echo '=== 1. Postings per source ==='
SELECT source,
       count(*)                                           AS postings,
       count(*) FILTER (WHERE is_open)                    AS open,
       count(*) FILTER (WHERE is_berlin)                  AS berlin,
       count(*) FILTER (WHERE is_open AND is_berlin)      AS open_berlin,
       count(*) FILTER (WHERE duplicate_of IS NOT NULL)   AS duplicates,
       count(*) FILTER (WHERE description_text IS NULL)   AS no_text,
       count(*) FILTER (WHERE workplace_structured IS NOT NULL) AS workplace_known
FROM core.postings
GROUP BY source
ORDER BY source;

\echo '=== 2. Keys are unique (expect 0 rows) ==='
SELECT posting_key, count(*) FROM core.postings GROUP BY 1 HAVING count(*) > 1;

\echo '=== 3. Jobboerse postings found on a company board ==='
SELECT j.company AS jobboerse_company, j.title AS jobboerse_title, j.duplicate_of
FROM core.postings j
WHERE j.duplicate_of IS NOT NULL
ORDER BY 3;

\echo '=== 4. Possible misses: Jobboerse employer looks like a board company, but no title matched ==='
SELECT j.company AS jobboerse_company, j.title AS jobboerse_title, j.title_norm
FROM core.postings j
WHERE j.source = 'jobboerse' AND j.duplicate_of IS NULL
  AND EXISTS (SELECT 1 FROM core.postings a
              WHERE a.source <> 'jobboerse'
                AND replace(j.company_norm, ' ', '') LIKE replace(a.company_norm, ' ', '') || '%')
ORDER BY 1, 2;

\echo '=== 5. Open company-board postings outside Berlin that mention Germany or remote (rule to decide) ==='
SELECT source, company, title, location_raw, workplace_structured
FROM core.postings
WHERE source <> 'jobboerse' AND is_open AND NOT is_berlin
  AND (location_raw ILIKE ANY (ARRAY['%germany%', '%deutschland%', '%(de)%', '%remote%', '%european union%', '%europe%']))
ORDER BY company, title
LIMIT 40;

\echo '=== 6. HTML left in descriptions (expect 0 or close to 0) ==='
SELECT source,
       count(*) FILTER (WHERE description_text ~ '<[a-zA-Z/][^>]*>') AS with_tags,
       count(*) FILTER (WHERE description_text ~ '&[a-zA-Z]+;|&#[0-9]+;') AS with_entities,
       round(avg(length(description_text)))                           AS avg_chars
FROM core.postings
GROUP BY source
ORDER BY source;

\echo '=== 7. One example per source (text shortened) ==='
SELECT DISTINCT ON (source)
       source, company, title, location_raw, is_berlin, workplace_structured, published_at,
       first_seen, last_seen, is_open, left(replace(description_text, E'\n', ' | '), 160) AS text_start
FROM core.postings
WHERE is_open AND is_berlin
ORDER BY source, posting_key;
