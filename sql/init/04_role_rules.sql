-- Stage 1, step 1.4 (part 1): which postings are data roles, decided by rules on the job title.
--
-- Rules live in tables, so they can be changed without touching the queries
-- (in stage 2 they become dbt seeds). The title is matched case-insensitively
-- against PostgreSQL regular expressions (\m = start of a word, \M = end of a word).
-- Jobbörse's own "hauptberuf" is not used: it is too noisy (07.12: "Turbine Heat
-- Transfer Design Engineer" had hauptberuf "Data Engineer").
--
-- Safe to re-run: tables are refilled and the view is recreated in one transaction.
-- Run after 03_core_postings.sql (scripts/apply_sql.sh runs all files in order).

BEGIN;

-- Role families and whether they count as a data role in the report.
CREATE TABLE IF NOT EXISTS config.role_families (
    role_family  text    PRIMARY KEY,
    is_data_role boolean NOT NULL,
    label        text    NOT NULL
);

-- Rules: "exclude" wins over everything; among "include" rules the lowest priority
-- number that matches decides the family; "student" only sets a flag.
CREATE TABLE IF NOT EXISTS config.role_rules (
    rule_id     integer PRIMARY KEY,
    kind        text    NOT NULL CHECK (kind IN ('exclude', 'include', 'student')),
    priority    integer NOT NULL,
    role_family text    REFERENCES config.role_families (role_family),
    pattern     text    NOT NULL,
    note        text,
    CHECK ((kind = 'include') = (role_family IS NOT NULL))
);

DROP VIEW IF EXISTS core.posting_roles;
TRUNCATE config.role_rules, config.role_families;

INSERT INTO config.role_families (role_family, is_data_role, label) VALUES
    -- decided 07.12: counted in the report
    ('analytics_engineer', true,  'Analytics Engineer'),
    ('data_engineer',      true,  'Data Engineer'),
    ('product_analyst',    true,  'Product Analyst'),
    ('bi_analyst',         true,  'BI Analyst'),
    ('data_analyst',       true,  'Data Analyst'),
    ('business_analyst',   true,  'Business / Pricing Analyst'),
    ('data_other',         true,  'Data governance, data consulting, knowledge graphs'),
    -- decided 07.12: visible in the data, not counted
    ('data_scientist',     false, 'Data Scientist'),
    ('ml_ai_engineer',     false, 'ML / AI Engineer'),
    ('analyst_other',      false, 'Other analyst (fraud, risk, finance, logistics, SOC …)');

INSERT INTO config.role_rules (rule_id, kind, priority, role_family, pattern, note) VALUES
    -- exclude: "data" in the title, but not a data job
    (1,  'exclude', 0, NULL, 'data ?cent(er|re)s?\M',          'Data Center Operations Engineer, Electrical Engineer Data Centers'),
    (2,  'exclude', 0, NULL, '\mntt data\M',                    'company name in the title'),
    (3,  'exclude', 0, NULL, '\mbim\M',                         'building information modelling'),
    (4,  'exclude', 0, NULL, '\mdokumenten',                    'Dokumenten- und Datenmanager'),

    -- include, checked in this order
    (10, 'include', 10, 'analytics_engineer', 'analytics[- ]engineer',              'also "Data & Analytics Engineer", "AI Analytics Engineer"'),
    (11, 'include', 10, 'analytics_engineer', '\mbi[- ]engineer',                   NULL),

    (15, 'include', 15, 'ml_ai_engineer', '\mai[- ]agent|\mki[- ]agent',        '"AI Agent Developer … & Data Engineering" is an AI job'),

    (20, 'include', 20, 'data_engineer', 'data[- ]?engineer',                       'also "Data-Engineer", "KI Data Engineer"'),
    (21, 'include', 20, 'data_engineer', 'data[- ]platform',                        NULL),
    (22, 'include', 20, 'data_engineer', 'data[- ]architect',                       NULL),
    (23, 'include', 20, 'data_engineer', 'data[- ]migration',                       NULL),
    (24, 'include', 20, 'data_engineer', 'data (&|and|und) ai (platform|engineer)', '"Data & AI Engineer", "Data & AI Platform Expert"'),
    (25, 'include', 20, 'data_engineer', '\mdatabase\M|\mdatenbank',               '"Expert Database Management"'),
    (26, 'include', 20, 'data_engineer', '\metl\M|datenprojekt',                    NULL),

    (30, 'include', 30, 'data_scientist', 'data[- ]?scien',                         'Data Scientist, Data Science'),
    (31, 'include', 30, 'data_scientist', 'applied scientist|predictive analytics', NULL),

    (40, 'include', 40, 'ml_ai_engineer', 'machine learning|\mml\M',               NULL),
    (41, 'include', 40, 'ml_ai_engineer', '\mai[- ]engineer|\mki[- ]?(engineer|entwickler)', 'also "AI Engineering"'),
    (42, 'include', 40, 'ml_ai_engineer', '\mai[- ](agent[- ])?developer|applied ai|\mllm\M|generative ai|genai|künstliche intelligenz', NULL),

    (50, 'include', 50, 'product_analyst', 'product[- ]analyst',                    NULL),

    (60, 'include', 60, 'bi_analyst', '\mbi[- ]analyst|business intelligence|power ?bi|reporting[- ]analyst', NULL),

    (70, 'include', 70, 'data_analyst', 'data[- ]?analy|datenanaly',                'Data Analyst, Data-Analysis, Data Analytics'),
    (71, 'include', 70, 'data_analyst', '(web|digital|marketing|product|people|hr|sales|finance)[- ]analytics', NULL),
    (72, 'include', 70, 'data_analyst', 'tracking specialist|data strategy',        NULL),

    (75, 'include', 75, 'business_analyst', '\mbusiness[- ]analy|\mpricing[- ]analy', NULL),

    (80, 'include', 80, 'analyst_other', '\manalyst|\manalytiker',                  'Fraud / Risk / Finance / Logistics / SOC Analyst'),

    -- "data manager" and "Datenassistent" left out on purpose (07.12): they matched
    -- engineering documentation (Asset / Technical Data Manager) and data entry jobs
    (90, 'include', 90, 'data_other', 'data governance|data quality|data (consultant|steward)|data (&|and|und) analytics|knowledge graph|ontolog', NULL),

    -- student / entry jobs: a flag next to the family
    (100, 'student', 0, NULL, 'werk ?student|working student|\mintern\M|internship|praktik|doktorand|\mph\.?d\M|trainee|thesis|abschlussarbeit', NULL);

-- Family of one title: (role_family, matched_pattern, excluded_by, is_student_role)
CREATE OR REPLACE FUNCTION core.role_of(
    title text,
    OUT role_family text, OUT matched_pattern text, OUT excluded_by text, OUT is_student_role boolean)
LANGUAGE sql STABLE AS $$
    WITH ex AS (
        SELECT pattern FROM config.role_rules
        WHERE kind = 'exclude' AND title ~* pattern
        ORDER BY priority, rule_id LIMIT 1
    ),
    inc AS (
        SELECT role_family, pattern FROM config.role_rules
        WHERE kind = 'include' AND title ~* pattern
        ORDER BY priority, rule_id LIMIT 1
    )
    SELECT
        CASE WHEN (SELECT pattern FROM ex) IS NULL THEN (SELECT role_family FROM inc) END,
        CASE WHEN (SELECT pattern FROM ex) IS NULL THEN (SELECT pattern FROM inc) END,
        (SELECT pattern FROM ex),
        EXISTS (SELECT 1 FROM config.role_rules WHERE kind = 'student' AND title ~* pattern)
$$;

CREATE VIEW core.posting_roles AS
SELECT
    p.posting_key,
    r.role_family,
    coalesce(f.is_data_role, false) AS is_data_role,
    r.is_student_role,
    r.matched_pattern,
    r.excluded_by
FROM core.postings p
CROSS JOIN LATERAL core.role_of(p.title) r
LEFT JOIN config.role_families f ON f.role_family = r.role_family;

COMMIT;
