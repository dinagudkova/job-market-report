#!/usr/bin/env bash
# Reloads config.company_boards from config/companies.csv in one transaction:
# if anything fails (e.g. an unknown ats value), the old list stays.
#
# Usage (from the repository root, with `docker compose up -d` running):
#   bash scripts/load_companies.sh

set -euo pipefail

{
  echo "BEGIN;"
  echo "TRUNCATE config.company_boards;"
  echo "\\copy config.company_boards (company, ats, slug) FROM STDIN WITH (FORMAT csv, HEADER true)"
  grep -v '^[[:space:]]*#' config/companies.csv | grep -v '^[[:space:]]*$'
  echo "\\."
  echo "COMMIT;"
  echo "SELECT ats, count(*) AS boards FROM config.company_boards GROUP BY ats ORDER BY ats;"
} | docker compose exec -T postgres sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
