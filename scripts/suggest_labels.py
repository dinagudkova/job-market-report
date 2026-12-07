#!/usr/bin/env python3
"""Label the evaluation sample with a strong model, as suggestions for the human reviewer.

Every field comes with the exact quote from the posting that supports it and a Russian
translation of that quote, so a reviewer who reads German slowly can check the value quickly.
The rules are eval/labeling_guide.md, sent as is, so the model and the human use the same rules.

Output: one JSON line per posting in samples/eval_suggestions.jsonl (git-ignored: quotes are job
text). Postings already in the output are skipped, so the script can be re-run after an error.

Usage (from the repository root):
    python3 scripts/suggest_labels.py --limit 1      # one posting first, to see a real answer
    python3 scripts/suggest_labels.py                # the rest of the sample

The API key is read from ANTHROPIC_API_KEY in the environment or in .env. Standard library only.
"""
import argparse
import csv
import datetime as dt
import hashlib
import json
import os
import re
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
import urllib.error
import urllib.request

API_URL = "https://api.anthropic.com/v1/messages"
API_VERSION = "2023-06-01"
PRICE_IN, PRICE_OUT = 4.0, 20.0   # USD per million tokens, Claude Opus 5.5, checked 07.12.2026

FIELDS = {
    "german_requirement": ["required", "nice_to_have", "not_mentioned"],
    "german_level": ["A1-A2", "B1-B2", "C1-C2", "native", "not_specified", ""],
    "seniority": ["intern_student", "junior", "mid", "senior", "lead", "not_specified"],
    "workplace": ["onsite", "hybrid", "remote", "not_specified"],
    "remote_region": ["germany", "eu", "worldwide", "other", "not_specified", ""],
}
SALARY_PERIODS = ["year", "month", "hour", ""]

INSTRUCTIONS = """You label job postings to build a reference dataset. A person will review every \
label you give, so each one must be easy to check.

Follow the labeling guide below exactly, including its general rules and look-alikes.

For every field return:
- "value": the label, using only the allowed values. Use "" where the guide says "leave empty".
  Numbers are written as digits only, without separators ("45000"), or "" if there is no number.
- "quote": the words from the posting (title or description) that decide the value, copied exactly,
  character for character, in the original language, at most 30 words. If several places matter,
  give the most specific one. If the value is not_mentioned / not_specified / empty because the
  text says nothing, use "".
- "quote_ru": a Russian translation of the quote ("" if the quote is "").

Also return:
- "summary_ru": two or three sentences in Russian: the role, the company, and what matters for the
  fields above.
- "comment_ru": in Russian, any doubt, contradiction or rule you had to interpret; "" if none.
  Also note here a salary in a currency other than euros or a tariff without numbers.

=== LABELING GUIDE ===
"""


def field_schema(values, description):
    return {
        "type": "object",
        "properties": {
            "value": {"type": "string", "enum": values, "description": description},
            "quote": {"type": "string"},
            "quote_ru": {"type": "string"},
        },
        "required": ["value", "quote", "quote_ru"],
        "additionalProperties": False,
    }


def output_schema():
    props = {name: field_schema(values, name) for name, values in FIELDS.items()}
    props["experience_years_min"] = {
        "type": "object",
        "properties": {
            "value": {"type": "string", "description": "whole number of years as digits, or empty string"},
            "quote": {"type": "string"},
            "quote_ru": {"type": "string"},
        },
        "required": ["value", "quote", "quote_ru"],
        "additionalProperties": False,
    }
    props["salary"] = {
        "type": "object",
        "properties": {
            "min": {"type": "string", "description": "digits only, or empty string"},
            "max": {"type": "string", "description": "digits only, or empty string"},
            "period": {"type": "string", "enum": SALARY_PERIODS},
            "quote": {"type": "string"},
            "quote_ru": {"type": "string"},
        },
        "required": ["min", "max", "period", "quote", "quote_ru"],
        "additionalProperties": False,
    }
    props["summary_ru"] = {"type": "string"}
    props["comment_ru"] = {"type": "string"}
    order = ["german_requirement", "german_level", "experience_years_min", "seniority", "workplace",
             "remote_region", "salary", "summary_ru", "comment_ru"]
    return {"type": "object", "properties": {k: props[k] for k in order}, "required": order,
            "additionalProperties": False}


# ---------- checks on the answer ----------

def squash(s):
    return re.sub(r"\s+", " ", s or "").strip().casefold()


def digits_or_empty(v, name, problems):
    v = (v or "").strip()
    if v == "":
        return ""
    if not re.fullmatch(r"\d+", v):
        problems.append(f"{name}: not a whole number: {v!r}")
        return ""
    return str(int(v))


def check(answer, text):
    """Return (labels as in eval/labels.csv, problems). Enum values are compared ignoring case."""
    problems = []
    labels = {}
    for name, allowed in FIELDS.items():
        raw = (answer[name]["value"] or "").strip()
        match = next((a for a in allowed if a.casefold() == raw.casefold()), None)
        if match is None:
            problems.append(f"{name}: value not allowed: {raw!r}")
            match = ""
        labels[name] = match
    labels["experience_years_min"] = digits_or_empty(answer["experience_years_min"]["value"], "experience_years_min", problems)
    sal = answer["salary"]
    labels["salary_min"] = digits_or_empty(sal["min"], "salary_min", problems)
    labels["salary_max"] = digits_or_empty(sal["max"], "salary_max", problems)
    period = (sal["period"] or "").strip().casefold()
    labels["salary_period"] = period if period in SALARY_PERIODS else ""

    # Same clean-up as the labeling page, so model and human labels are comparable
    if labels["german_requirement"] == "not_mentioned":
        labels["german_level"] = ""
    elif labels["german_level"] == "":
        problems.append("german_level is empty although German is mentioned")
    if labels["workplace"] != "remote":
        labels["remote_region"] = ""
    elif labels["remote_region"] == "":
        problems.append("remote_region is empty although workplace is remote")
    if labels["salary_min"] == "" and labels["salary_max"] == "":
        labels["salary_period"] = ""
    elif labels["salary_period"] == "":
        problems.append("salary without period")
    if labels["salary_min"] and labels["salary_max"] and int(labels["salary_min"]) > int(labels["salary_max"]):
        problems.append("salary_min > salary_max")

    # A quote that is not in the text is a sign the model made it up
    hay = squash(text)
    for name in list(FIELDS) + ["experience_years_min", "salary"]:
        q = answer[name]["quote"]
        if q and squash(q) not in hay:
            problems.append(f"{name}: quote not found in the text")
    return labels, problems


# ---------- API ----------

def read_env(path):
    values = {}
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    k, v = line.split("=", 1)
                    values[k.strip()] = v.strip().strip('"').strip("'")
    return values


def call_api(key, body, tries=5):
    data = json.dumps(body).encode("utf-8")
    for attempt in range(1, tries + 1):
        req = urllib.request.Request(API_URL, data=data, method="POST", headers={
            "x-api-key": key, "anthropic-version": API_VERSION, "content-type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            detail = e.read().decode("utf-8", "replace")[:500]
            retry = e.code in (429, 500, 502, 503, 504, 529)
            print(f"  HTTP {e.code}: {detail}", file=sys.stderr)
            if not retry or attempt == tries:
                raise
            wait = e.headers.get("retry-after")
            if wait and wait.isdigit():
                time.sleep(int(wait) + 1)
                continue
        except urllib.error.URLError as e:
            print(f"  network error: {e.reason}", file=sys.stderr)
            if attempt == tries:
                raise
        time.sleep(10 * attempt)


def posting_text(row):
    return f"Title: {row['title']}\n\n{row['description_text']}"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sample", default="samples/eval_sample.csv")
    ap.add_argument("--guide", default="eval/labeling_guide.md")
    ap.add_argument("--out", default="samples/eval_suggestions.jsonl")
    ap.add_argument("--model", default="claude-opus-5-5")
    ap.add_argument("--split", choices=["all", "dev", "test"], default="all")
    ap.add_argument("--limit", type=int, default=0, help="at most this many new postings (0 = all)")
    ap.add_argument("--workers", type=int, default=3, help="requests in parallel")
    args = ap.parse_args()

    key = os.environ.get("ANTHROPIC_API_KEY") or read_env(".env").get("ANTHROPIC_API_KEY")
    if not key:
        sys.exit("No ANTHROPIC_API_KEY: add it to .env in the repository root (see eval/README.md).")

    csv.field_size_limit(sys.maxsize)
    with open(args.sample, encoding="utf-8", newline="") as f:
        rows = sorted(csv.DictReader(f), key=lambda r: int(r["pick_order"]))
    if args.split != "all":
        rows = [r for r in rows if r["split"] == args.split]

    with open(args.guide, encoding="utf-8") as f:
        guide = f.read()
    system = INSTRUCTIONS + guide
    guide_md5 = hashlib.md5(guide.encode("utf-8")).hexdigest()

    done = set()
    if os.path.exists(args.out):
        with open(args.out, encoding="utf-8") as f:
            done = {json.loads(line)["posting_key"] for line in f if line.strip()}
    todo = [r for r in rows if r["posting_key"] not in done]
    if args.limit:
        todo = todo[:args.limit]
    print(f"{len(rows)} postings in the sample, {len(done)} already in {args.out}, labeling {len(todo)} now")

    lock = threading.Lock()
    stats = {"in": 0, "out": 0, "failed": 0}

    def label(job):
        n, row = job
        text = posting_text(row)
        body = {
            "model": args.model,
            "max_tokens": 4000,
            "system": system,
            "messages": [{"role": "user", "content": "Label this job posting.\n\n<posting>\n" + text + "\n</posting>"}],
            "output_config": {"format": {"type": "json_schema", "schema": output_schema()}},
        }
        head = f"[{n}/{len(todo)}] #{row['pick_order']} {row['split']}/{row.get('text_language', '')} {row['title'][:60]}"
        try:
            resp = call_api(key, body)
        except Exception as e:  # noqa: BLE001 - keep going, the posting is retried on the next run
            with lock:
                print(f"{head}\n  skipped after retries: {e}", file=sys.stderr)
                stats["failed"] += 1
            return
        usage = resp.get("usage", {})
        stop = resp.get("stop_reason")
        block = next((b for b in resp.get("content", []) if b.get("type") == "text"), None)
        error = None
        if stop != "end_turn" or block is None:
            error = f"stop_reason={stop}"
        else:
            try:
                answer = json.loads(block["text"])
                labels, problems = check(answer, text)
            except (ValueError, KeyError, TypeError, AttributeError) as e:
                error = f"answer does not match the schema: {e}"
        with lock:
            stats["in"] += usage.get("input_tokens", 0)
            stats["out"] += usage.get("output_tokens", 0)
            if error:
                print(f"{head}\n  skipped: {error}", file=sys.stderr)
                stats["failed"] += 1
                return
            record = {
                "posting_key": row["posting_key"], "split": row["split"], "text_language": row.get("text_language", ""),
                "model": resp.get("model", args.model), "guide_md5": guide_md5,
                "created_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
                "usage": usage, "labels": labels, "problems": problems, "answer": answer,
            }
            with open(args.out, "a", encoding="utf-8") as f:
                f.write(json.dumps(record, ensure_ascii=False) + "\n")
            print(head)
            print("  " + ", ".join(f"{k}={v}" for k, v in labels.items() if v))
            for p in problems:
                print(f"  ! {p}")

    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        list(pool.map(label, enumerate(todo, 1)))
    failed = stats["failed"]
    tokens_in, tokens_out = stats["in"], stats["out"]

    print(f"\nDone: {len(todo) - failed} labeled, {failed} skipped (run again to retry them).")
    print(f"Tokens this run: {tokens_in} in, {tokens_out} out "
          f"(about ${tokens_in * PRICE_IN / 1e6 + tokens_out * PRICE_OUT / 1e6:.2f} at Opus 5.5 list prices; check the Console for the real cost).")


if __name__ == "__main__":
    main()
