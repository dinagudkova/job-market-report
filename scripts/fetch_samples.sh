#!/usr/bin/env bash
# Downloads the current public job board of every company in config/companies.csv
# into samples/ (git-ignored), so we can look at the real API responses
# before designing the common format.
#
# Usage (from the repository root):  bash scripts/fetch_samples.sh

set -u

CSV="config/companies.csv"
OUT="samples"
mkdir -p "$OUT"

printf '%-28s %-10s %-6s %s\n' "company" "ats" "http" "file"

grep -v '^[[:space:]]*#' "$CSV" | tail -n +2 | while IFS=, read -r company ats slug || [ -n "${slug:-}" ]; do
  # strip spaces and Windows line endings
  ats=$(printf '%s' "$ats" | tr -d '[:space:]')
  slug=$(printf '%s' "$slug" | tr -d '[:space:]')
  [ -z "$slug" ] && continue

  # The slug goes into a URL (for Personio even into the host name):
  # letters, digits, - and _ only; a dot is allowed in paths but not in a host name.
  pattern='^[A-Za-z0-9._-]+$'
  [ "$ats" = "personio" ] && pattern='^[A-Za-z0-9_-]+$'
  if ! printf '%s' "$slug" | grep -Eq "$pattern"; then
    printf '%-28s %-10s %-6s %s\n' "$company" "$ats" "SKIP" "invalid slug: $slug"
    continue
  fi

  case "$ats" in
    greenhouse)
      url="https://boards-api.greenhouse.io/v1/boards/${slug}/jobs?content=true"
      file="$OUT/greenhouse_${slug}.json" ;;
    ashby)
      url="https://api.ashbyhq.com/posting-api/job-board/${slug}?includeCompensation=true"
      file="$OUT/ashby_${slug}.json" ;;
    personio)
      url="https://${slug}.jobs.personio.de/xml?language=en"
      file="$OUT/personio_${slug}.xml" ;;
    *)
      printf '%-28s %-10s %-6s %s\n' "$company" "$ats" "SKIP" "unknown ats"
      continue ;;
  esac

  code=$(curl -sS -m 60 -o "$file" -w '%{http_code}' "$url" 2>/dev/null)
  printf '%-28s %-10s %-6s %s\n' "$company" "$ats" "$code" "$file"
  sleep 1

  # Personio: also fetch the feed without ?language=en, to see whether
  # postings published only in German are missing from the English feed.
  if [ "$ats" = "personio" ]; then
    file_de="$OUT/personio_${slug}_default.xml"
    code=$(curl -sS -m 60 -o "$file_de" -w '%{http_code}' "https://${slug}.jobs.personio.de/xml" 2>/dev/null)
    printf '%-28s %-10s %-6s %s\n' "$company" "$ats" "$code" "$file_de"
    sleep 1
  fi
done

echo
echo "Postings per file:"
python3 scripts/inspect_sample.py --count "$OUT"/*
