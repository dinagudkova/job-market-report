-- Checks for core.posting_tools (step 1.4, part 2). Read-only.
\pset pager off

\echo '=== 1. Tools in open data-role postings (duplicates left out) ==='
WITH base AS (
    SELECT p.posting_key
    FROM core.postings p JOIN core.posting_roles r USING (posting_key)
    WHERE p.is_open AND r.is_data_role AND p.duplicate_of IS NULL AND p.description_text IS NOT NULL
)
SELECT t.category, t.tool,
       count(pt.posting_key) AS postings,
       round(100.0 * count(pt.posting_key) / (SELECT count(*) FROM base)) AS pct
FROM config.tool_terms t
LEFT JOIN core.posting_tools pt ON pt.tool_id = t.tool_id AND pt.posting_key IN (SELECT posting_key FROM base)
GROUP BY t.category, t.tool
ORDER BY postings DESC, t.tool;

\echo '=== 2. Open data-role postings and how many tools each mentions ==='
SELECT count(*) AS postings,
       count(*) FILTER (WHERE n = 0) AS without_tools,
       round(avg(n), 1) AS avg_tools
FROM (
    SELECT p.posting_key, count(pt.tool_id) AS n
    FROM core.postings p
    JOIN core.posting_roles r USING (posting_key)
    LEFT JOIN core.posting_tools pt USING (posting_key)
    WHERE p.is_open AND r.is_data_role AND p.duplicate_of IS NULL AND p.description_text IS NOT NULL
    GROUP BY p.posting_key
) x;
