-- Checks for core.posting_roles (step 1.4). Read-only.
-- "In scope" here = open, and Berlin or remote or Germany / EU in the location
-- (the final report flag comes in step 1.6, when AI fills in the work format).
\pset pager off

\echo '=== 1. Role families of open postings in scope, by source ==='
WITH s AS (
    SELECT p.source, r.role_family, r.is_data_role
    FROM core.postings p JOIN core.posting_roles r USING (posting_key)
    WHERE p.is_open AND p.duplicate_of IS NULL
      AND (p.is_berlin OR p.workplace_structured = 'remote'
           OR p.location_raw ILIKE ANY (ARRAY['%germany%', '%deutschland%', '%european union%']))
)
SELECT coalesce(role_family, '(none)') AS role_family, bool_or(is_data_role) AS counted,
       count(*) FILTER (WHERE source = 'jobboerse') AS jobboerse,
       count(*) FILTER (WHERE source <> 'jobboerse') AS company_boards,
       count(*) AS total
FROM s GROUP BY 1 ORDER BY 2 DESC, 5 DESC;

\echo '=== 2. Data roles: titles per family (open) ==='
SELECT r.role_family, r.is_student_role AS student, p.source, left(p.company, 30) AS company, left(p.title, 80) AS title
FROM core.postings p JOIN core.posting_roles r USING (posting_key)
WHERE p.is_open AND r.is_data_role
ORDER BY 1, 5;

\echo '=== 3. Borderline families (not counted): titles (open) ==='
SELECT r.role_family, left(p.company, 30) AS company, left(p.title, 80) AS title
FROM core.postings p JOIN core.posting_roles r USING (posting_key)
WHERE p.is_open AND r.role_family IN ('analyst_other', 'data_other')
ORDER BY 1, 3;

\echo '=== 4. Excluded by a rule (open) ==='
SELECT r.excluded_by, left(p.title, 80) AS title
FROM core.postings p JOIN core.posting_roles r USING (posting_key)
WHERE p.is_open AND r.excluded_by IS NOT NULL
ORDER BY 1, 2;

\echo '=== 5. Not classified, but the title mentions data words (open) - possible misses ==='
SELECT p.source, left(p.company, 30) AS company, left(p.title, 80) AS title
FROM core.postings p JOIN core.posting_roles r USING (posting_key)
WHERE p.is_open AND r.role_family IS NULL AND r.excluded_by IS NULL
  AND p.title ~* '(data|daten|analy|\mbi\M|\mki\M|\mai\M|insight|metric|tracking|sql|scien|\mml\M|automation|knowledge)'
ORDER BY 3;
