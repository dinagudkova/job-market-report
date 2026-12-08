#!/usr/bin/env python3
"""Accuracy of the AI labels (ai.posting_labels) against the reference labels (eval/labels.csv).

For every prompt version and model that has answers on the chosen split: accuracy per field with a
95% confidence interval (Wilson), all fields at once, by text language, share of needs_review,
tokens and cost. Each scored run is appended to eval/ai_runs.csv (the history of runs).

Tune the prompt on dev only. The test split is scored once at the end, with --final, so the
final score is not fitted to it.

Usage (from the repository root, with `docker compose up -d` running):
    python3 scripts/score_ai_labels.py                      # dev, with the list of disagreements
    python3 scripts/score_ai_labels.py --split test --final # the final score, once
    python3 scripts/score_ai_labels.py --split test --final --details --no-history  # then: where it errs
"""
import argparse
import csv
import datetime as dt
import io
import math
import os
import shlex
import subprocess
import sys
from collections import defaultdict

FIELDS = ["german_requirement", "german_level", "experience_years_min", "seniority", "workplace",
          "remote_region", "salary_min", "salary_max", "salary_period"]
# USD per million tokens (input, output), list prices checked 07.12.2026
PRICES = {"claude-haiku-5-5": (0.10, 0.50), "claude-sonnet-5-5": (2.0, 10.0), "claude-opus-5-5": (4.0, 20.0)}
DEFAULT_PSQL = "docker compose exec -T postgres sh -c 'psql -X -q -v ON_ERROR_STOP=1 -U \"$POSTGRES_USER\" -d \"$POSTGRES_DB\"'"

QUERY = (
    "\\copy (SELECT DISTINCT ON (posting_key, prompt_version, model) "
    "posting_key, prompt_version, model, status, problems, german_requirement, german_level, "
    "experience_years_min, seniority, workplace, remote_region, salary_min, salary_max, salary_period, "
    "input_tokens, output_tokens FROM ai.posting_labels WHERE status <> 'error' "
    "ORDER BY posting_key, prompt_version, model, labeled_at DESC) TO STDOUT WITH (FORMAT csv, HEADER true)\n"
)


def wilson(k, n, z=1.96):
    if n == 0:
        return 0.0, 0.0
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return max(0.0, c - h), min(1.0, c + h)


def pct(k, n):
    if n == 0:
        return "–"
    lo, hi = wilson(k, n)
    return f"{100 * k / n:.0f}% ({k}/{n}; {100 * lo:.0f}–{100 * hi:.0f})"


def norm(field, v):
    v = (v or "").strip()
    if field in ("experience_years_min", "salary_min", "salary_max") and v:
        try:
            return str(int(float(v)))
        except ValueError:
            return v
    return v


def load_ai(psql):
    out = subprocess.run(shlex.split(psql) if not psql.startswith("docker") else ["sh", "-c", psql],
                         input=QUERY, capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit("Could not read ai.posting_labels:\n" + out.stderr)
    return list(csv.DictReader(io.StringIO(out.stdout)))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--split", choices=["dev", "test"], default="dev")
    ap.add_argument("--final", action="store_true", help="required for --split test")
    ap.add_argument("--labels", default="eval/labels.csv")
    ap.add_argument("--sample", default="eval/sample.csv")
    ap.add_argument("--history", default="eval/ai_runs.csv")
    ap.add_argument("--no-history", action="store_true", help="do not append to the history")
    ap.add_argument("--details", action="store_true",
                    help="list the disagreements (always on for dev; for test only after the final score is recorded)")
    ap.add_argument("--psql", default=DEFAULT_PSQL, help=argparse.SUPPRESS)
    args = ap.parse_args()
    if args.split == "test" and not args.final:
        sys.exit("The test split is scored once, at the end: add --final if this is that run.")

    with open(args.sample, encoding="utf-8", newline="") as f:
        sample = {r["posting_key"]: r for r in csv.DictReader(f) if r["split"] == args.split}
    with open(args.labels, encoding="utf-8", newline="") as f:
        ref = {r["posting_key"]: r for r in csv.DictReader(f) if r["posting_key"] in sample}
    missing_ref = set(sample) - set(ref)
    if missing_ref:
        print(f"Warning: {len(missing_ref)} postings of {args.split} have no reference label and are left out.\n")

    runs = defaultdict(dict)
    for r in load_ai(args.psql):
        if r["posting_key"] in ref:
            runs[(r["prompt_version"], r["model"])][r["posting_key"]] = r
    if not runs:
        sys.exit(f"No AI answers for the {args.split} postings yet: run the workflow in mode '{args.split}'.")

    today = dt.date.today().isoformat()
    history_rows = []
    for (prompt, model), answers in sorted(runs.items()):
        keys = sorted(answers)
        n = len(keys)
        print(f"## {args.split}: prompt {prompt}, model {model}")
        print(f"\nAnswered {n} of {len(ref)} postings; needs_review: "
              f"{sum(answers[k]['status'] == 'needs_review' for k in keys)}.\n")
        langs = {"all": keys, "de": [k for k in keys if sample[k]["text_language"] == "de"],
                 "en": [k for k in keys if sample[k]["text_language"] == "en"]}
        print("| Field | All | German texts | English texts |")
        print("|---|---|---|---|")
        acc = {}
        for field in FIELDS + ["all fields"]:
            cells = []
            for group, ks in langs.items():
                if field == "all fields":
                    k = sum(all(norm(f, ref[p].get(f)) == norm(f, answers[p].get(f)) for f in FIELDS) for p in ks)
                else:
                    k = sum(norm(field, ref[p].get(field)) == norm(field, answers[p].get(field)) for p in ks)
                cells.append(pct(k, len(ks)))
                if group == "all":
                    acc[field] = round(k / n, 3) if n else None
            print(f"| {field} | " + " | ".join(cells) + " |")

        tin = sum(int(answers[k]["input_tokens"] or 0) for k in keys)
        tout = sum(int(answers[k]["output_tokens"] or 0) for k in keys)
        price = PRICES.get(model)
        cost = round(tin * price[0] / 1e6 + tout * price[1] / 1e6, 4) if price else None
        print(f"\nTokens: {tin} in, {tout} out" + (f", about ${cost:.2f} at list prices "
              f"(${cost / n * 1000:.2f} per 1000 postings)." if cost is not None else "."))

        if args.split == "dev" or args.details:
            print(f"\n### Disagreements ({args.split})\n")
            for p in keys:
                for f in FIELDS:
                    h, m = norm(f, ref[p].get(f)), norm(f, answers[p].get(f))
                    if h != m:
                        print(f"- #{sample[p]['pick_order']} {f}: reference `{h or '∅'}`, AI `{m or '∅'}`")
        print()
        history_rows.append({"date": today, "split": args.split, "prompt_version": prompt, "model": model,
                             "postings": n, "needs_review": sum(answers[k]["status"] == "needs_review" for k in keys),
                             **{f: acc[f] for f in FIELDS}, "all_fields": acc["all fields"],
                             "input_tokens": tin, "output_tokens": tout, "cost_usd": cost})

    if not args.no_history:
        new = not os.path.exists(args.history)
        with open(args.history, "a", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(history_rows[0]), lineterminator="\n")
            if new:
                w.writeheader()
            w.writerows(history_rows)
        print(f"Appended {len(history_rows)} row(s) to {args.history}.")


if __name__ == "__main__":
    main()
