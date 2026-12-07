#!/usr/bin/env bash
# Applies every file in sql/init/ in order to the running database.
# All files are safe to re-run, so use this after changing any of them
# (views that depend on each other are recreated in the right order).
#
# Usage (from the repository root, with `docker compose up -d` running):
#   bash scripts/apply_sql.sh

set -euo pipefail

for f in sql/init/*.sql; do
  echo "== $f"
  docker compose exec -T postgres sh -c \
    'PGOPTIONS="--client-min-messages=warning" psql -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < "$f"
done
echo "done"
