-- Stage 1: company career boards (Greenhouse, Ashby, Personio) as a second source.

CREATE SCHEMA IF NOT EXISTS config;

-- Which boards to collect. Filled from config/companies.csv by scripts/load_companies.sh.
CREATE TABLE IF NOT EXISTS config.company_boards (
    ats     text    NOT NULL CHECK (ats IN ('greenhouse', 'ashby', 'personio')),
    slug    text    NOT NULL,
    company text    NOT NULL,
    active  boolean NOT NULL DEFAULT true,
    PRIMARY KEY (ats, slug),
    -- the slug is put into a URL (for Personio into the host name): no slashes, no dots for Personio
    CONSTRAINT company_boards_slug_check CHECK (
        slug ~ '^[A-Za-z0-9._-]+$' AND (ats <> 'personio' OR slug !~ '[.]')
    )
);

-- One row per board per day: did the request work and how many postings came back.
-- A board that suddenly returns 404 or 0 postings is visible here.
CREATE TABLE IF NOT EXISTS raw.ats_board_fetch_log (
    snapshot_date  date        NOT NULL,
    ats            text        NOT NULL,
    slug           text        NOT NULL,
    http_status    integer,
    postings_count integer,
    error          text,
    fetched_at     timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (snapshot_date, ats, slug)
);

-- Daily snapshot: every posting on the board that day, as returned by the API,
-- but without the long description fields (those go to ats_posting_texts).
CREATE TABLE IF NOT EXISTS raw.ats_postings_snapshot (
    snapshot_date date        NOT NULL,
    ats           text        NOT NULL,
    slug          text        NOT NULL,
    job_id        text        NOT NULL,
    payload       jsonb       NOT NULL,
    fetched_at    timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (snapshot_date, ats, slug, job_id)
);

-- Description fields, stored once per version: a new row appears only when the text changes.
--   ashby:      {"descriptionHtml": ..., "descriptionPlain": ...}
--   greenhouse: {"content": ...}
--   personio:   {"jobDescriptions": ..., "jobDescriptionCombined": ...}
CREATE TABLE IF NOT EXISTS raw.ats_posting_texts (
    ats           text        NOT NULL,
    slug          text        NOT NULL,
    job_id        text        NOT NULL,
    description   jsonb       NOT NULL,
    content_hash  text        GENERATED ALWAYS AS (md5(description::text)) STORED,
    first_seen_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (ats, slug, job_id, content_hash)
);
