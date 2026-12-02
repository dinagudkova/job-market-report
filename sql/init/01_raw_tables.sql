CREATE SCHEMA IF NOT EXISTS raw;

-- One row per search term per day: totals and facet counts as returned by the API.
CREATE TABLE IF NOT EXISTS raw.jobboerse_search_meta (
    snapshot_date  date        NOT NULL,
    search_term    text        NOT NULL,
    max_ergebnisse integer,
    facetten       jsonb,
    fetched_at     timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (snapshot_date, search_term)
);

-- Daily snapshot: every posting the search returned on a given day.
CREATE TABLE IF NOT EXISTS raw.jobboerse_search_snapshot (
    snapshot_date date        NOT NULL,
    search_term   text        NOT NULL,
    refnr         text        NOT NULL,  -- referenznummer from the v6 search
    payload       jsonb       NOT NULL,
    fetched_at    timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (snapshot_date, search_term, refnr)
);

-- Full posting details (v4 jobdetails), fetched once per new refnr.
CREATE TABLE IF NOT EXISTS raw.jobboerse_job_details (
    refnr      text        PRIMARY KEY,
    payload    jsonb       NOT NULL,
    fetched_at timestamptz NOT NULL DEFAULT now()
);
