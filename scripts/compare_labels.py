#!/usr/bin/env python3
"""How far can the model suggestions be trusted? Compares them with the human labels.

1. Agreement on postings labeled by hand without suggestions (label_source = human: all dev
   postings and the English test postings), per field and by language.
2. For postings labeled with suggestions (label_source = model_checked): how many fields the
   reviewer changed.

Prints Markdown with numbers only, no job text, so the output can go into the repository.

Usage (from the repository root):
    python3 scripts/compare_labels.py
    python3 scripts/compare_labels.py > eval/annotator_agreement.md
"""
import argparse
import csv
import json
import math
import sys
from collections import defaultdict

FIELDS = ["german_requirement", "german_level", "experience_years_min", "seniority", "workplace",
          "remote_region", "salary_min", "salary_max", "salary_period"]


def wilson(k, n, z=1.96):
    if n == 0:
        return (0.0, 0.0)
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return (max(0.0, c - h), min(1.0, c + h))


def pct(k, n):
    if n == 0:
        return "–"
    lo, hi = wilson(k, n)
    return f"{100 * k / n:.0f}% ({k}/{n}; 95% CI {100 * lo:.0f}–{100 * hi:.0f}%)"


def norm(field, v):
    v = (v or "").strip()
    if field in ("experience_years_min", "salary_min", "salary_max") and v:
        try:
            return str(int(float(v)))
        except ValueError:
            return v
    return v


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--labels", default="eval/labels.csv")
    ap.add_argument("--suggestions", default="samples/eval_suggestions.jsonl")
    ap.add_argument("--sample", default="eval/sample.csv", help="for split and language of each posting")
    args = ap.parse_args()

    with open(args.labels, encoding="utf-8", newline="") as f:
        human = {r["posting_key"]: r for r in csv.DictReader(f)}
    with open(args.suggestions, encoding="utf-8") as f:
        model = {}
        for line in f:
            if line.strip():
                rec = json.loads(line)
                model[rec["posting_key"]] = rec
    with open(args.sample, encoding="utf-8", newline="") as f:
        lang = {r["posting_key"]: r.get("text_language", "") for r in csv.DictReader(f)}
    model_names = sorted({m.get("model", "") for m in model.values()})

    blind = [k for k, r in human.items() if (r.get("label_source") or "human") == "human" and k in model]
    checked = [k for k, r in human.items() if r.get("label_source") == "model_checked"]

    out = ["# Model suggestions vs. human labels", "",
           f"Model: {', '.join(model_names)}. Human labels: `{args.labels}`.", ""]

    out += ["## Agreement on postings labeled without suggestions", "",
            f"{len(blind)} postings (dev and English test, labeled by hand before seeing any suggestion).", ""]
    groups = {"all": blind, "de": [k for k in blind if lang.get(k) == "de"], "en": [k for k in blind if lang.get(k) == "en"]}
    out += ["| Field | All | German texts | English texts |", "|---|---|---|---|"]
    for field in FIELDS + ["all fields"]:
        cells = []
        for keys in groups.values():
            if field == "all fields":
                k = sum(all(norm(f, human[p].get(f)) == norm(f, model[p]["labels"].get(f)) for f in FIELDS) for p in keys)
            else:
                k = sum(norm(field, human[p].get(field)) == norm(field, model[p]["labels"].get(field)) for p in keys)
            cells.append(pct(k, len(keys)))
        out.append(f"| {field} | " + " | ".join(cells) + " |")

    disagreements = defaultdict(list)
    for p in blind:
        for f in FIELDS:
            h, m = norm(f, human[p].get(f)), norm(f, model[p]["labels"].get(f))
            if h != m:
                disagreements[f].append(f"`{p}`: human `{h or '∅'}`, model `{m or '∅'}`")
    if disagreements:
        out += ["", "### Disagreements", ""]
        for f in FIELDS:
            for line in disagreements.get(f, []):
                out.append(f"- {f}: {line}")

    out += ["", "## Postings labeled with suggestions", ""]
    if checked:
        changed = defaultdict(int)
        postings_changed = 0
        for p in checked:
            fields = (human[p].get("changed_fields") or "").split()
            postings_changed += bool(fields)
            for f in fields:
                changed[f] += 1
        total = len(checked) * len(FIELDS)
        out += [f"{len(checked)} postings reviewed; the reviewer changed at least one field in "
                f"{postings_changed} of them and {sum(changed.values())} of {total} field values in all.", "",
                "| Field | Changed |", "|---|---|"]
        out += [f"| {f} | {changed.get(f, 0)} |" for f in FIELDS]
    else:
        out.append("None yet.")

    missing = [k for k, r in human.items() if (r.get("label_source") or "human") == "human" and k not in model]
    if missing:
        out += ["", f"Not compared, no suggestion for: {len(missing)} postings."]
    print("\n".join(out))


if __name__ == "__main__":
    sys.exit(main())
