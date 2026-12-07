-- Stage 1, step 1.4 (part 2): which tools a posting mentions, decided by a dictionary of
-- regular expressions matched against the description text.
--
-- The dictionary lives in a table, so it can be changed without touching the queries
-- (in stage 2 it becomes a dbt seed). Patterns were checked on 74 data-role descriptions
-- on 07.12 (sample snippets for every ambiguous tool). Tools with no match are kept on
-- purpose: "nobody asks for X" is also a finding.
--
-- Safe to re-run. Run after 03_core_postings.sql (scripts/apply_sql.sh runs all files in order).

BEGIN;

CREATE TABLE IF NOT EXISTS config.tool_terms (
    tool_id        integer PRIMARY KEY,
    category       text    NOT NULL,
    tool           text    NOT NULL UNIQUE,
    pattern        text    NOT NULL,          -- PostgreSQL regex: \m = start of a word, \M = end of a word
    case_sensitive boolean NOT NULL DEFAULT false,
    note           text
);

DROP VIEW IF EXISTS core.posting_tools;
TRUNCATE config.tool_terms;

INSERT INTO config.tool_terms (tool_id, category, tool, pattern, case_sensitive, note) VALUES
    -- languages
    (1,  'language', 'SQL',                     '\msql\M', false, '"T-SQL" counts too; "PostgreSQL" does not (no word start)'),
    (2,  'language', 'Python',                  '\mpython\M', false, NULL),
    (3,  'language', 'R',                       '(^|[^[:alnum:]&])R([,/;).]| (und|and|or|oder)|$)|\mRStudio\M', true, 'only in lists like "Python oder R,"; "R&D" does not count'),
    (4,  'language', 'Scala',                   '\mscala\M', false, NULL),
    (5,  'language', 'Java',                    '\mjava\M', false, NULL),
    (6,  'language', 'Go',                      '\mgolang\M|(^|[^[:alnum:]])Go([,/;).]| (und|and|or|oder))', true, 'only in lists, like R'),
    (7,  'language', 'JavaScript / TypeScript', '\mjavascript\M|\mtypescript\M', false, NULL),
    (8,  'language', 'Bash / Shell',            '\mbash\M|shell[- ]script', false, NULL),
    -- warehouses and lakehouses
    (20, 'warehouse', 'Snowflake',              '\msnowflake\M', false, NULL),
    (21, 'warehouse', 'BigQuery',               '\mbig ?query\M', false, NULL),
    (22, 'warehouse', 'Redshift',               '\mredshift\M', false, NULL),
    (23, 'warehouse', 'Databricks',             '\mdatabricks\M', false, NULL),
    (24, 'warehouse', 'Microsoft Fabric',       '\mfabric\M', false, 'checked 07.12: all matches were Microsoft / MS Fabric'),
    (25, 'warehouse', 'Synapse',                '\msynapse\M', false, NULL),
    (26, 'warehouse', 'ClickHouse',             '\mclickhouse\M', false, NULL),
    (27, 'warehouse', 'DuckDB',                 '\mduckdb\M', false, NULL),
    (28, 'warehouse', 'Teradata',               '\mteradata\M', false, NULL),
    -- operational databases
    (40, 'database', 'PostgreSQL',              '\mpostgres', false, NULL),
    (41, 'database', 'MySQL',                   '\mmysql\M', false, NULL),
    (42, 'database', 'SQL Server',              'sql server|\mmssql\M|\mt-sql\M', false, NULL),
    (43, 'database', 'Oracle',                  '\moracle\M', false, NULL),
    (44, 'database', 'MongoDB',                 '\mmongo', false, NULL),
    (45, 'database', 'SAP HANA / BW',           '\mhana\M|\msap bw\M|\mbw/4', false, NULL),
    -- pipelines and orchestration
    (60, 'pipeline', 'dbt',                     '\mdbt\M', false, NULL),
    (61, 'pipeline', 'Spark',                   '\m(py)?spark\M', false, NULL),
    (62, 'pipeline', 'Kafka',                   '\mkafka\M', false, NULL),
    (63, 'pipeline', 'Flink',                   '\mflink\M', false, NULL),
    (64, 'pipeline', 'Airflow',                 '\mairflow\M', false, NULL),
    (65, 'pipeline', 'Dagster',                 '\mdagster\M', false, NULL),
    (66, 'pipeline', 'Prefect',                 '\mprefect\M', false, NULL),
    (67, 'pipeline', 'Azure Data Factory',      'data factory|\madf\M', false, NULL),
    (68, 'pipeline', 'Fivetran / Airbyte',      '\mfivetran\M|\mairbyte\M', false, NULL),
    (69, 'pipeline', 'Informatica / Talend / SSIS', '\minformatica\M|\mtalend\M|\mssis\M', false, NULL),
    -- BI and spreadsheets
    (80, 'bi', 'Tableau',                       '\mtableau\M', false, NULL),
    (81, 'bi', 'Power BI',                      '\mpower ?bi\M', false, NULL),
    (82, 'bi', 'Looker',                        '\mlooker\M(?! ?studio)', false, 'Looker Studio is counted separately'),
    (83, 'bi', 'Looker Studio',                 'looker ?studio|data ?studio', false, NULL),
    (84, 'bi', 'Metabase / Superset',           '\mmetabase\M|\msuperset\M', false, NULL),
    (85, 'bi', 'Qlik',                          '\mqlik', false, '"Talend/Qlik" (data integration) also matches'),
    (86, 'bi', 'Excel',                         '\mexcel\M', false, NULL),
    (87, 'bi', 'Google Sheets',                 'google sheets|\mgsheets\M', false, NULL),
    -- product and web analytics
    (100, 'product_analytics', 'Google Analytics',     'google analytics|\mga ?4\M', false, NULL),
    (101, 'product_analytics', 'Adobe Analytics',      'adobe analytics', false, NULL),
    (102, 'product_analytics', 'Amplitude / Mixpanel', '\mamplitude\M|\mmixpanel\M', false, NULL),
    (103, 'product_analytics', 'Tag management',       'tag manager|\mgtm\M|tealium|server[- ]side tracking', false, NULL),
    -- cloud
    (120, 'cloud', 'AWS',                       '\maws\M|amazon web services', false, NULL),
    (121, 'cloud', 'Azure',                     '\mazure\M', false, NULL),
    (122, 'cloud', 'GCP',                       '\mgcp\M|google cloud', false, NULL),
    -- infrastructure and engineering practice
    (140, 'infra', 'Docker',                    '\mdocker\M', false, NULL),
    (141, 'infra', 'Kubernetes',                '\mkubernetes\M|\mk8s\M', false, NULL),
    (142, 'infra', 'Terraform',                 '\mterraform\M', false, NULL),
    (143, 'infra', 'Git',                       '\mgit\M|\mgithub\M(?! copilot)|\mgitlab\M', false, '"GitHub Copilot" is an AI assistant, not Git'),
    (144, 'infra', 'CI/CD',                     '\mci ?/ ?cd\M', false, NULL),
    -- AI
    (160, 'ai', 'LLM / GenAI',                  '\mllms?\M|large language model|generative ai|\mgenai\M|gen ai', false, NULL),
    (161, 'ai', 'ML libraries',                 'scikit|sklearn|tensorflow|pytorch|xgboost', false, NULL),
    (162, 'ai', 'AI coding assistants',         'claude code|github copilot|\mcodex\M|cursor (ide|ai)', false, 'added 07.12: already asked for in job ads'),
    -- modelling, metrics, quality
    (180, 'modelling', 'Data modelling',        'data model|datenmodell|dimensional|star schema|kimball|data vault', false, NULL),
    (181, 'modelling', 'Semantic layer / metrics', 'semantic layer|metricflow|lookml|\mcube\.dev|metrics layer', false, NULL),
    (182, 'quality', 'Data quality / contracts', 'data quality|datenqualit|great expectations|data contract|data observability', false, 'broad: any mention of data quality'),
    -- methods
    (200, 'method', 'A/B testing',              'a/b[- ]?test|\mab[- ]test|split[- ]test|experimental design|experiment design|experimentation platform', false, '"experimentation frameworks" for AI agents does not count'),
    (201, 'method', 'Statistics (incl. degree field)', 'statisti', false, 'often the field of the degree ("Studium Statistik, Mathematik"), not a skill');

-- One row per posting and tool it mentions.
CREATE VIEW core.posting_tools AS
SELECT p.posting_key, t.tool_id, t.category, t.tool
FROM core.postings p
JOIN config.tool_terms t
  ON CASE WHEN t.case_sensitive THEN p.description_text ~ t.pattern
          ELSE p.description_text ~* t.pattern END
WHERE p.description_text IS NOT NULL;

COMMIT;
