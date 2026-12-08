-- Step 1.6: AI labeling of postings (German, experience, seniority, work format, salary).
--
-- ai.prompts         versions of the prompt; a version is never changed, a new one is added
-- ai.settings        prompt version and model for the daily run (one row)
-- ai.posting_labels  every AI answer, with prompt version, model, status and the quotes
-- eval.sample        the 100 postings of the evaluation sample (keys from eval/sample.csv)
-- ai.postings_to_label(mode, model, prompt_version, limit)
--                    what the n8n workflow sends to the model next
--
-- Safe to re-run: tables are created if missing, functions and views are replaced.

BEGIN;

CREATE SCHEMA IF NOT EXISTS ai;
CREATE SCHEMA IF NOT EXISTS eval;

CREATE TABLE IF NOT EXISTS ai.prompts (
    prompt_version text PRIMARY KEY CHECK (prompt_version ~ '^v[0-9]+$'),
    system_text    text        NOT NULL,   -- instructions + labeling guide, sent as the system prompt
    output_schema  jsonb       NOT NULL,   -- JSON schema of the answer (structured outputs)
    text_md5       text        NOT NULL,   -- md5 of system_text and schema, to refuse silent edits
    created_at     timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ai.settings (
    id             boolean PRIMARY KEY DEFAULT true CHECK (id),   -- exactly one row
    prompt_version text NOT NULL,
    model          text NOT NULL,
    max_per_run    int  NOT NULL DEFAULT 200 CHECK (max_per_run > 0)
);

CREATE TABLE IF NOT EXISTS ai.posting_labels (
    label_id             bigserial PRIMARY KEY,
    posting_key          text        NOT NULL,
    description_hash     text        NOT NULL,   -- md5 of the text that was labeled (core.postings.description_hash)
    prompt_version       text        NOT NULL,
    model                text        NOT NULL,
    status               text        NOT NULL CHECK (status IN ('ok', 'needs_review', 'error')),
    problems             text,                   -- why needs_review / error, '; '-separated
    german_requirement   text CHECK (german_requirement IN ('required', 'nice_to_have', 'not_mentioned')),
    german_level         text CHECK (german_level IN ('A1-A2', 'B1-B2', 'C1-C2', 'native', 'not_specified')),
    experience_years_min int  CHECK (experience_years_min BETWEEN 0 AND 30),
    seniority            text CHECK (seniority IN ('intern_student', 'junior', 'mid', 'senior', 'lead', 'not_specified')),
    workplace            text CHECK (workplace IN ('onsite', 'hybrid', 'remote', 'not_specified')),
    remote_region        text CHECK (remote_region IN ('germany', 'eu', 'worldwide', 'other', 'not_specified')),
    salary_min           numeric CHECK (salary_min >= 0),
    salary_max           numeric CHECK (salary_max >= 0),
    salary_period        text CHECK (salary_period IN ('year', 'month', 'hour')),
    comment              text,
    evidence             jsonb,                  -- quote per field, as returned
    response             jsonb,                  -- the whole parsed answer
    stop_reason          text,
    input_tokens         int,
    output_tokens        int,
    n8n_execution_id     text,
    labeled_at           timestamptz NOT NULL DEFAULT now()
);

-- One answer per text, prompt and model. Errors are not counted, so a failed call is retried next run.
CREATE UNIQUE INDEX IF NOT EXISTS posting_labels_one_answer
    ON ai.posting_labels (posting_key, description_hash, prompt_version, model)
    WHERE status <> 'error';

CREATE TABLE IF NOT EXISTS eval.sample (
    pick_order    int  PRIMARY KEY,
    split         text NOT NULL CHECK (split IN ('dev', 'test')),
    posting_key   text NOT NULL UNIQUE,
    source        text,
    source_group  text,
    text_language text,
    role_family   text
);

-- ---------------------------------------------------------------------------
-- Postings to send to the model.
--   p_mode 'daily'        open postings with a role family, not duplicates
--          'dev' / 'test' / 'eval'   the evaluation sample (split, or all 100)
--   p_model, p_prompt_version   NULL = the values in ai.settings
--   p_limit                     NULL = ai.settings.max_per_run for daily, everything for the sample
-- A posting already answered for the same text, prompt and model is left out.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ai.postings_to_label(
    p_mode text,
    p_model text DEFAULT NULL,
    p_prompt_version text DEFAULT NULL,
    p_limit int DEFAULT NULL)
RETURNS TABLE (
    posting_key text, description_hash text, prompt_version text, model text,
    posting_text text, system_text text, output_schema jsonb)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    v_model  text;
    v_prompt text;
    v_limit  int;
BEGIN
    IF p_mode NOT IN ('daily', 'dev', 'test', 'eval') THEN
        RAISE EXCEPTION 'mode must be daily, dev, test or eval, not %', p_mode;
    END IF;
    SELECT coalesce(nullif(p_model, ''), s.model),
           coalesce(nullif(p_prompt_version, ''), s.prompt_version),
           CASE WHEN p_mode = 'daily' THEN coalesce(p_limit, s.max_per_run) ELSE p_limit END
      INTO v_model, v_prompt, v_limit
      FROM ai.settings s;
    IF v_model IS NULL THEN
        RAISE EXCEPTION 'ai.settings is empty';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM ai.prompts pr WHERE pr.prompt_version = v_prompt) THEN
        RAISE EXCEPTION 'prompt % is not in ai.prompts (load it with scripts/load_prompt.py)', v_prompt;
    END IF;

    RETURN QUERY
    WITH candidates AS (
        SELECT p.posting_key, p.description_hash, p.title, p.description_text,
               coalesce(e.pick_order, 0) AS pick_order, p.first_seen
        FROM core.postings p
        LEFT JOIN eval.sample e ON e.posting_key = p.posting_key
        WHERE p.description_text IS NOT NULL
          AND CASE p_mode
                WHEN 'daily' THEN p.is_open
                                  AND p.duplicate_of IS NULL
                                  AND EXISTS (SELECT 1 FROM core.posting_roles r
                                              WHERE r.posting_key = p.posting_key AND r.role_family IS NOT NULL)
                WHEN 'eval'  THEN e.posting_key IS NOT NULL
                ELSE e.split = p_mode
              END
    )
    SELECT c.posting_key, c.description_hash, pr.prompt_version, v_model,
           'Title: ' || c.title || E'\n\n' || c.description_text,
           pr.system_text, pr.output_schema
    FROM candidates c
    CROSS JOIN ai.prompts pr
    WHERE pr.prompt_version = v_prompt
      AND NOT EXISTS (
          SELECT 1 FROM ai.posting_labels l
          WHERE l.posting_key = c.posting_key
            AND l.description_hash = c.description_hash
            AND l.prompt_version = v_prompt
            AND l.model = v_model
            AND l.status <> 'error')
    ORDER BY c.pick_order, c.first_seen DESC, c.posting_key
    LIMIT v_limit;
END;
$$;

-- Daily run starts with prompt v1 and the cheapest model; changed by hand after the evaluation (step 1.7)
INSERT INTO ai.settings (prompt_version, model) VALUES ('v1', 'claude-haiku-5-5')
ON CONFLICT (id) DO NOTHING;

-- Latest answer per posting for the current text, with the prompt and model in ai.settings
CREATE OR REPLACE VIEW ai.current_labels AS
SELECT DISTINCT ON (l.posting_key) l.*
FROM ai.posting_labels l
JOIN core.postings p ON p.posting_key = l.posting_key AND p.description_hash = l.description_hash
JOIN ai.settings s ON s.prompt_version = l.prompt_version AND s.model = l.model
WHERE l.status <> 'error'
ORDER BY l.posting_key, l.labeled_at DESC;

COMMIT;
