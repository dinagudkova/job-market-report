# Berlin data job market report

A small automation project that collects data job postings in Berlin every day and (in later stages) turns them into a weekly market report.

**Current stage: 0 — raw collector.** n8n takes a daily snapshot of open postings from the German Federal Employment Agency job board (Jobbörse) and stores the API responses as they are in PostgreSQL. No AI and no transformations yet: the goal is to start building history (which postings appear, change and disappear) as early as possible.

## How it works

```mermaid
flowchart LR
    T1[Schedule Trigger<br/>daily 10:30 Berlin] --> S
    T0[Manual trigger<br/>for tests] --> S
    S[Search terms<br/>5 roles] --> H[Jobbörse search<br/>v6, paginated]
    H --> M[Meta rows] --> PM[(raw.jobboerse_search_meta)]
    H --> R[Snapshot rows] --> PS[(raw.jobboerse_search_snapshot)]
    PS --> N[New refnr<br/>SQL: no details yet] --> D[Jobbörse details<br/>v4, retry + continue on error]
    D --> DR[Details rows] --> PD[(raw.jobboerse_job_details)]
```

1. **Search terms**: Data Analyst, Product Analyst, BI Analyst, Analytics Engineer, Data Engineer (Berlin, 25 km radius, regular jobs only).
2. **Jobbörse search** calls the search API once per term and pages through results in pages of 100, stopping when a page has fewer than 100 postings (max 10 pages, 500 ms between requests).
3. Two branches save the same responses to two tables:
   - **search_meta**: one row per term per day with the total count and the facet counts the API already computes (employers, home office, private agencies, publication age, industries).
   - **search_snapshot**: one row per posting per term per day. Daily snapshots show when a posting appeared, changed or disappeared.
4. **Details branch**: after the snapshot is saved, a SQL query finds postings from today's snapshot that have no full text yet. Only those are fetched (one request at a time, 300 ms apart, 3 retries) and saved to **job_details**. The full text has to be collected while the posting is open: once it is closed, it is gone from the API.

All inserts use *skip on conflict*, so running the workflow twice on the same day does not create duplicates.

## Data

| Table | Grain | Key |
|---|---|---|
| `raw.jobboerse_search_meta` | search term × day | `snapshot_date, search_term` |
| `raw.jobboerse_search_snapshot` | posting × search term × day | `snapshot_date, search_term, refnr` |
| `raw.jobboerse_job_details` | posting | `refnr` |

API responses are stored unchanged in `jsonb` columns (ELT: load first, model later).

First snapshot (2026-12-02): 210 rows in the snapshot = 158 unique postings (the same posting often matches several search terms). Totals per term: Data Engineer 131, Analytics Engineer 37, Data Analyst 29, BI Analyst 9, Product Analyst 4.

## Findings about the API

The Jobbörse API is not officially documented; it is the public API behind arbeitsagentur.de, used with the public client id `jobboerse-jobsuche` (not a secret).

- Search: `pc/v4/jobs` now returns `403 No match found for request`; `pc/v6/jobs` works. Postings are in `ergebnisliste`, the id is `referenznummer`.
- Details: `pc/v4/jobdetails/{base64(referenznummer)}` works, while `pc/v6/jobdetails` returns 403.
- Search is fuzzy: "Data Analyst" also returns controllers, BIM managers and retail roles. Everything is stored raw; relevance filtering comes later.
- Reposts are visible in the data: `datumErsteVeroeffentlichung` (first publication) can be months before `veroeffentlichungszeitraum.von` (current publication).
- Details include the full text (`stellenangebotsBeschreibung`) and a private agency flag (`istPrivateArbeitsvermittlung`).

## Run it locally

Requirements: Docker Desktop.

```bash
cp .env.example .env          # then set your own POSTGRES_PASSWORD
docker compose up -d          # n8n on http://localhost:5678, PostgreSQL on localhost:5433
```

Tables are created automatically from `sql/init/` on the first start.

In n8n:
1. Create a **Postgres** credential: host `postgres`, port `5432`, database `jobs`, user `jobs`, your password, SSL disabled. (Inside Docker the database is reached by its service name and internal port.)
2. Import `workflows/jobboerse_daily_snapshot.json` (workflow menu → Import from file) and select the credential in the four Postgres nodes.
3. Run it once with **Execute**, then **Publish** to activate the daily schedule.

Useful checks:

```bash
docker compose exec postgres psql -U jobs -d jobs -c "SELECT snapshot_date, count(*) FROM raw.jobboerse_search_snapshot GROUP BY 1 ORDER BY 1;"
docker compose exec postgres psql -U jobs -d jobs -c "SELECT (SELECT count(DISTINCT refnr) FROM raw.jobboerse_search_snapshot) AS unique_postings, (SELECT count(*) FROM raw.jobboerse_job_details) AS with_details;"
```

## Limitations

- The API is unofficial and can change without notice (it already did: see v4 → v6 above).
- n8n runs on a laptop: a day is skipped when the machine is off at the scheduled time. Missing days are visible in `snapshot_date`.
- Jobbörse covers tech startups poorly; company career pages are planned as a second source.

## Roadmap

- **Stage 1 — automation + AI:** company career pages (Greenhouse, Ashby, Personio) as a second source; rule-based tool detection; LLM extraction (German level, seniority, experience, work format, salary) into strict JSON with validation and a manual-review flag; accuracy on a hand-labelled set; weekly email summary; error workflow with notifications.
- **Stage 2 — analytics engineering:** dbt models (star schema, many-to-many posting ↔ skill), snapshots for history, tests.
- **Stage 3 — semantic layer:** metrics in MetricFlow, questions to an LLM answered through metrics instead of raw SQL, Metabase dashboard.

No API keys or passwords are stored in this repository: the database password lives only in `.env` (git-ignored), and the exported workflow references the n8n credential by name only.
