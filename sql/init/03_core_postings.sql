-- Stage 1, step 1.3: one common format for all sources (Jobbörse + company career boards).
--
-- Only functions and views: everything is recomputed from raw.* on every query,
-- so a changed rule applies to the whole history at once.
-- Safe to re-run: the views are dropped and created again in one transaction.

BEGIN;

CREATE SCHEMA IF NOT EXISTS core;

DROP VIEW IF EXISTS core.posting_roles;   -- depends on core.postings; recreated by 04_role_rules.sql
DROP VIEW IF EXISTS core.posting_tools;   -- depends on core.postings; recreated by 05_tool_terms.sql
DROP VIEW IF EXISTS ai.current_labels;    -- depends on core.postings; recreated by 06_ai_labels.sql
DROP VIEW IF EXISTS core.postings;
DROP VIEW IF EXISTS core.ats_postings;
DROP VIEW IF EXISTS core.jobboerse_postings;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- Trims all kinds of white space at both ends: spaces, tabs, line breaks,
-- no-break space (U+00A0), zero-width space (U+200B), BOM (U+FEFF).
CREATE OR REPLACE FUNCTION core.trim_all(t text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT nullif(regexp_replace(t, '^[[:space:]\u00a0\u2000-\u200b\u202f\u3000\ufeff]+|[[:space:]\u00a0\u2000-\u200b\u202f\u3000\ufeff]+$', '', 'g'), '')
$$;

-- A character for a code point; '' for codes PostgreSQL cannot store (0, surrogates, > U+10FFFF).
CREATE OR REPLACE FUNCTION core.safe_chr(code int) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN code BETWEEN 1 AND 1114111 AND code NOT BETWEEN 55296 AND 57343 THEN chr(code) ELSE '' END
$$;

-- Decodes HTML entities: named ones that occur in job ads and numeric ones (&#8211; &#x2013;).
CREATE OR REPLACE FUNCTION core.decode_entities(t text) RETURNS text
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
    m    text[];
    code int;
    ent  text;
    ch   text;
BEGIN
    IF t IS NULL THEN
        RETURN NULL;
    END IF;
    -- named entities; "&amp;" is decoded last, so "&amp;uuml;" stays the text "&uuml;"
    FOR ent, ch IN
        SELECT * FROM (VALUES
            ('&nbsp;', ' '), ('&lt;', '<'), ('&gt;', '>'), ('&quot;', '"'), ('&apos;', ''''),
            ('&auml;', 'ä'), ('&ouml;', 'ö'), ('&uuml;', 'ü'), ('&Auml;', 'Ä'), ('&Ouml;', 'Ö'), ('&Uuml;', 'Ü'),
            ('&szlig;', 'ß'), ('&euro;', '€'), ('&ndash;', '–'), ('&mdash;', '—'), ('&hellip;', '…'),
            ('&bull;', '•'), ('&middot;', '·'), ('&bdquo;', '„'), ('&ldquo;', '“'), ('&rdquo;', '”'),
            ('&lsquo;', '‘'), ('&rsquo;', '’'), ('&sbquo;', '‚'), ('&eacute;', 'é'), ('&copy;', '©'),
            ('&reg;', '®'), ('&trade;', '™'), ('&shy;', '')
        ) AS e(ent, ch)
    LOOP
        t := replace(t, ent, ch);
    END LOOP;
    t := replace(t, '&#39;', '''');
    LOOP
        m := regexp_match(t, '&#(\d{1,7});');
        EXIT WHEN m IS NULL;
        code := m[1]::int;
        t := replace(t, '&#' || m[1] || ';', core.safe_chr(code));
    END LOOP;
    LOOP
        m := regexp_match(t, '&#[xX]([0-9a-fA-F]{1,6});');
        EXIT WHEN m IS NULL;
        code := ('x' || lpad(m[1], 8, '0'))::bit(32)::int;
        t := regexp_replace(t, '&#[xX]' || m[1] || ';', core.safe_chr(code), 'g');
    END LOOP;
    RETURN replace(t, '&amp;', '&');   -- last, so "&amp;lt;" stays "&lt;" as text
END;
$$;

-- HTML -> plain text: block tags become line breaks, other tags are removed, entities decoded.
CREATE OR REPLACE FUNCTION core.html_to_text(html text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT nullif(btrim(
        regexp_replace(
            regexp_replace(
                core.decode_entities(
                    regexp_replace(
                        regexp_replace(html, '<\s*(br|/p|/li|/h[1-6]|/div|/tr|/ul|/ol)\s*/?\s*>', E'\n', 'gi'),
                        '<[^>]*>', ' ', 'g')),
                '[ \t ]+', ' ', 'g'),
            '\s*\n\s*(\n\s*)*', E'\n', 'g'),
        E' \n\t'), '')
$$;

-- Company name for matching: lower case, no legal form, no text in brackets.
-- "N26 GmbH" -> "n26", "aconium GmbH Hauptsitz Berlin" -> "aconium hauptsitz berlin"
CREATE OR REPLACE FUNCTION core.norm_company(name text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT nullif(btrim(regexp_replace(
        regexp_replace(
            regexp_replace(
                regexp_replace(lower(name), '\([^)]*\)', ' ', 'g'),
                '&\s*co\.?(?=$|[^[:alnum:]])', ' ', 'g'),               -- "GmbH & Co. KG"
            '(^|[^[:alnum:]])(gmbh|mbh|ag|se|kg|kgaa|ug|haftungsbeschränkt|ltd|limited|inc|llc|b\.?v|e\.?v)(?=$|[^[:alnum:]])', ' ', 'g'),
        '[^[:alnum:]]+', ' ', 'g')), '')
$$;

-- Job title for matching: lower case, no gender marker, no punctuation.
-- "Data Analyst (m/w/d)" and "Data Analyst (all genders)" -> "data analyst"
CREATE OR REPLACE FUNCTION core.norm_title(title text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT nullif(btrim(regexp_replace(
        regexp_replace(
            regexp_replace(
                regexp_replace(lower(title),
                    '\(\s*(all\s+genders?|alle\s+geschlechter|gn|d)\s*\)', ' ', 'g'),
                '(^|[^[:alnum:]])[mwfdxh*]\s*([/|,]\s*[mwfdxh*]\s*){1,3}(?=$|[^[:alnum:]])', ' ', 'g'),
            '[^[:alnum:]]+', ' ', 'g'),
        '\s+', ' ', 'g')), '')
$$;

-- ---------------------------------------------------------------------------
-- Jobbörse: one row per refnr (the same posting appears under several search terms and every day)
-- ---------------------------------------------------------------------------
CREATE VIEW core.jobboerse_postings AS
WITH seen AS (
    SELECT refnr,
           min(snapshot_date) AS first_seen,
           max(snapshot_date) AS last_seen,
           array_agg(DISTINCT search_term ORDER BY search_term) AS search_terms
    FROM raw.jobboerse_search_snapshot
    GROUP BY refnr
),
latest AS (
    SELECT DISTINCT ON (refnr) refnr, payload
    FROM raw.jobboerse_search_snapshot
    ORDER BY refnr, snapshot_date DESC, fetched_at DESC
),
newest AS (
    SELECT max(snapshot_date) AS snapshot_date FROM raw.jobboerse_search_snapshot
)
SELECT
    'jobboerse:' || s.refnr                                              AS posting_key,
    'jobboerse'::text                                                    AS source,
    s.refnr                                                              AS source_job_id,
    NULL::text                                                           AS board_slug,
    core.trim_all(core.decode_entities(l.payload->>'firma'))             AS company,
    core.trim_all(core.decode_entities(l.payload->>'stellenangebotsTitel')) AS title,
    (SELECT string_agg(DISTINCT x->'adresse'->>'ort', '; ')
     FROM jsonb_array_elements(coalesce(l.payload->'stellenlokationen', '[]')) x
     WHERE nullif(btrim(x->'adresse'->>'ort'), '') IS NOT NULL)          AS location_raw,
    EXISTS (SELECT 1
            FROM jsonb_array_elements(coalesce(l.payload->'stellenlokationen', '[]')) x
            WHERE x->'adresse'->>'ort' ILIKE '%berlin%')                 AS is_berlin,
    CASE
        WHEN (l.payload->>'homeofficeprozent')::numeric >= 100 THEN 'remote'
        WHEN (l.payload->>'homeofficemoeglich')::boolean THEN 'hybrid'
    END                                                                  AS workplace_structured,
    (l.payload->>'datumErsteVeroeffentlichung')::date                    AS published_at,
    s.first_seen,
    s.last_seen,
    s.last_seen = n.snapshot_date                                        AS is_open,
    'https://www.arbeitsagentur.de/jobsuche/jobdetail/' || s.refnr       AS url,
    nullif(btrim(core.decode_entities(d.payload->>'stellenangebotsBeschreibung'), E' \n\t'), '')
                                                                         AS description_text,
    (d.payload->>'istPrivateArbeitsvermittlung')::boolean                AS is_recruitment_agency,
    (d.payload->>'istArbeitnehmerUeberlassung')::boolean                 AS is_temp_agency,
    s.search_terms
FROM seen s
JOIN latest l USING (refnr)
CROSS JOIN newest n
LEFT JOIN raw.jobboerse_job_details d USING (refnr);

-- ---------------------------------------------------------------------------
-- Company career boards: one row per (ats, slug, job_id)
-- ---------------------------------------------------------------------------
CREATE VIEW core.ats_postings AS
WITH seen AS (
    SELECT ats, slug, job_id,
           min(snapshot_date) AS first_seen,
           max(snapshot_date) AS last_seen
    FROM raw.ats_postings_snapshot
    GROUP BY ats, slug, job_id
),
latest AS (
    SELECT DISTINCT ON (ats, slug, job_id) ats, slug, job_id, payload
    FROM raw.ats_postings_snapshot
    ORDER BY ats, slug, job_id, snapshot_date DESC, fetched_at DESC
),
latest_text AS (
    SELECT DISTINCT ON (ats, slug, job_id) ats, slug, job_id, description
    FROM raw.ats_posting_texts
    ORDER BY ats, slug, job_id, first_seen_at DESC
),
-- last day the board answered: a posting missing on that day is closed;
-- a board that failed today does not close its postings
board_ok AS (
    SELECT ats, slug, max(snapshot_date) AS snapshot_date
    FROM raw.ats_board_fetch_log
    WHERE http_status = 200
    GROUP BY ats, slug
),
fields AS (
    SELECT
        l.ats, l.slug, l.job_id, t.description,
        core.trim_all(core.decode_entities(CASE l.ats WHEN 'personio' THEN l.payload->>'name' ELSE l.payload->>'title' END)) AS title,
        CASE l.ats
            WHEN 'greenhouse' THEN
                ARRAY[l.payload->'location'->>'name']
                || ARRAY(SELECT o->>'location' FROM jsonb_array_elements(coalesce(l.payload->'offices', '[]')) o)
            WHEN 'ashby' THEN
                ARRAY[l.payload->>'location', l.payload->'address'->'postalAddress'->>'addressLocality']
                || ARRAY(SELECT x->'address'->'postalAddress'->>'addressLocality'
                         FROM jsonb_array_elements(coalesce(l.payload->'secondaryLocations', '[]')) x)
            WHEN 'personio' THEN
                ARRAY[l.payload->>'office']
                || ARRAY(SELECT o FROM jsonb_array_elements_text(coalesce(l.payload->'additionalOffices', '[]')) o)
        END AS locations,
        CASE l.ats
            WHEN 'greenhouse' THEN l.payload->>'absolute_url'
            WHEN 'ashby'      THEN l.payload->>'jobUrl'
            WHEN 'personio'   THEN l.payload->>'applyUrl'
        END AS url,
        CASE l.ats
            WHEN 'greenhouse' THEN l.payload->>'first_published'
            WHEN 'ashby'      THEN l.payload->>'publishedAt'
            WHEN 'personio'   THEN l.payload->>'createdAt'
        END AS published_raw,
        CASE lower(l.payload->>'workplaceType')        -- Ashby only
            WHEN 'onsite' THEN 'onsite'
            WHEN 'hybrid' THEN 'hybrid'
            WHEN 'remote' THEN 'remote'
        END AS ashby_workplace
    FROM latest l
    LEFT JOIN latest_text t USING (ats, slug, job_id)
),
located AS (
    SELECT f.*,
           (SELECT string_agg(DISTINCT btrim(v), '; ')
            FROM unnest(f.locations) v
            WHERE nullif(btrim(v), '') IS NOT NULL) AS location_raw
    FROM fields f
)
SELECT
    l.ats || ':' || l.slug || ':' || l.job_id                            AS posting_key,
    l.ats                                                                AS source,
    l.job_id                                                             AS source_job_id,
    l.slug                                                               AS board_slug,
    coalesce(c.company, l.slug)                                          AS company,
    l.title,
    l.location_raw,
    coalesce(l.location_raw ILIKE '%berlin%', false)                     AS is_berlin,
    coalesce(
        l.ashby_workplace,
        CASE
            WHEN l.location_raw ILIKE '%remote%' THEN 'remote'
            WHEN l.location_raw ILIKE '%hybrid%' THEN 'hybrid'
        END)                                                             AS workplace_structured,
    (l.published_raw::timestamptz AT TIME ZONE 'Europe/Berlin')::date   AS published_at,
    s.first_seen,
    s.last_seen,
    s.last_seen >= b.snapshot_date                                       AS is_open,
    l.url,
    CASE l.ats
        WHEN 'greenhouse' THEN core.html_to_text(core.decode_entities(l.description->>'content'))
        WHEN 'ashby' THEN coalesce(nullif(btrim(l.description->>'descriptionPlain'), ''),
                                   core.html_to_text(l.description->>'descriptionHtml'))
        WHEN 'personio' THEN coalesce(
            (SELECT nullif(string_agg(concat_ws(E'\n', btrim(sec->>'name'), core.html_to_text(sec->>'value')), E'\n\n'), '')
             FROM jsonb_array_elements(coalesce(l.description->'jobDescriptions', '[]')) sec),
            core.html_to_text(l.description->>'jobDescriptionCombined'))
    END                                                                  AS description_text,
    false                                                                AS is_recruitment_agency,
    false                                                                AS is_temp_agency,
    NULL::text[]                                                         AS search_terms
FROM located l
JOIN seen s USING (ats, slug, job_id)
LEFT JOIN board_ok b USING (ats, slug)
LEFT JOIN config.company_boards c USING (ats, slug);

-- ---------------------------------------------------------------------------
-- All sources together + duplicates between Jobbörse and company boards
-- ---------------------------------------------------------------------------
CREATE VIEW core.postings AS
WITH all_postings AS (
    SELECT * FROM core.jobboerse_postings
    UNION ALL
    SELECT * FROM core.ats_postings
),
normalised AS (
    SELECT p.*,
           core.norm_company(p.company) AS company_norm,
           core.norm_title(p.title)     AS title_norm
    FROM all_postings p
),
-- A Jobbörse posting with the same title as a posting on the company's own board
-- is a duplicate; the company board version is the main one (richer fields).
-- Company match: the Jobbörse name starts with the board's company name ("n26 bank" ~ "n26").
duplicates AS (
    SELECT DISTINCT ON (j.posting_key)
           j.posting_key,
           a.posting_key AS duplicate_of
    FROM normalised j
    JOIN normalised a
      ON a.source <> 'jobboerse'
     AND a.title_norm = j.title_norm
     -- spaces ignored, so "Free Now GmbH" matches the board name "FREENOW"
     AND replace(j.company_norm, ' ', '') LIKE replace(a.company_norm, ' ', '') || '%'
    WHERE j.source = 'jobboerse'
    ORDER BY j.posting_key, a.is_open DESC NULLS LAST, a.last_seen DESC
)
SELECT
    n.posting_key, n.source, n.source_job_id, n.board_slug,
    n.company, n.company_norm, n.title, n.title_norm,
    n.location_raw, n.is_berlin, n.workplace_structured,
    n.published_at, n.first_seen, n.last_seen, n.is_open,
    n.url, n.description_text, md5(n.description_text) AS description_hash,
    n.is_recruitment_agency, n.is_temp_agency, n.search_terms,
    d.duplicate_of
FROM normalised n
LEFT JOIN duplicates d USING (posting_key);

COMMIT;
