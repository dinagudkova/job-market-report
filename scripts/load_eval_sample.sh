#!/usr/bin/env bash
# Loads the evaluation sample (keys only) from eval/sample.csv into eval.sample,
# so the AI labeling workflow can run on exactly these postings (modes dev / test / eval).
# One transaction: if anything fails, the old list stays.
#
# Usage (from the repository root, with `docker compose up -d` running):
#   bash scripts/load_eval_sample.sh

set -euo pipefail

{
  echo "BEGIN;"
  echo "TRUNCATE eval.sample;"
  echo "\\copy eval.sample (pick_order, split, posting_key, source, source_group, text_language, role_family) FROM STDIN WITH (FORMAT csv, HEADER true)"
  cat eval/sample.csv
  echo "\\."
  echo "COMMIT;"
  echo "SELECT s.split, count(*) AS postings, count(p.posting_key) AS found_in_core_postings"
  echo "FROM eval.sample s LEFT JOIN core.postings p USING (posting_key) GROUP BY s.split ORDER BY s.split;"
} | docker compose exec -T postgres sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
