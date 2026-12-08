#!/usr/bin/env python3
"""Builds a prompt version for the AI labeling step and prints the SQL that stores it in ai.prompts.

System prompt = prompts/label_postings_<version>.md + eval/labeling_guide.md, so the model and the
person labeling the evaluation sample follow the same rules. The answer schema (structured outputs)
is built here too.

A stored version is never changed: if <version> exists with a different text (the guide or the
instructions were edited), the SQL stops with an error; add a new version instead (v2, v3, ...).

Usage (from the repository root, with `docker compose up -d` running):
    python3 scripts/load_prompt.py v1 | docker compose exec -T postgres sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
"""
import hashlib
import json
import os
import re
import sys

ENUMS = {
    "german_requirement": ["required", "nice_to_have", "not_mentioned"],
    "german_level": ["A1-A2", "B1-B2", "C1-C2", "native", "not_specified", ""],
    "seniority": ["intern_student", "junior", "mid", "senior", "lead", "not_specified"],
    "workplace": ["onsite", "hybrid", "remote", "not_specified"],
    "remote_region": ["germany", "eu", "worldwide", "other", "not_specified", ""],
}
ORDER = ["german_requirement", "german_level", "experience_years_min", "seniority", "workplace",
         "remote_region", "salary", "comment"]


def field(value_schema):
    return {"type": "object",
            "properties": {"value": value_schema, "quote": {"type": "string"}},
            "required": ["value", "quote"], "additionalProperties": False}


def output_schema():
    props = {name: field({"type": "string", "enum": values}) for name, values in ENUMS.items()}
    props["experience_years_min"] = field({"type": "string", "description": "whole number of years as digits, or empty string"})
    props["salary"] = {
        "type": "object",
        "properties": {
            "min": {"type": "string", "description": "digits only, or empty string"},
            "max": {"type": "string", "description": "digits only, or empty string"},
            "period": {"type": "string", "enum": ["year", "month", "hour", ""]},
            "quote": {"type": "string"},
        },
        "required": ["min", "max", "period", "quote"], "additionalProperties": False,
    }
    props["comment"] = {"type": "string"}
    return {"type": "object", "properties": {k: props[k] for k in ORDER}, "required": ORDER,
            "additionalProperties": False}


def dollar_quote(text):
    tag = "$prompt$"
    while tag in text:
        tag = tag[:-1] + "x$"
    return f"{tag}{text}{tag}"


def main():
    if len(sys.argv) != 2 or not re.fullmatch(r"v\d+", sys.argv[1]):
        sys.exit("Usage: python3 scripts/load_prompt.py v1")
    version = sys.argv[1]
    path = f"prompts/label_postings_{version}.md"
    if not os.path.exists(path):
        sys.exit(f"{path} not found")
    with open(path, encoding="utf-8") as f:
        instructions = f.read().strip()
    with open("eval/labeling_guide.md", encoding="utf-8") as f:
        guide = f.read().strip()
    system_text = instructions + "\n\n=== LABELING GUIDE ===\n\n" + guide + "\n"
    schema = json.dumps(output_schema(), ensure_ascii=False, sort_keys=True)
    md5 = hashlib.md5((system_text + schema).encode("utf-8")).hexdigest()

    print(f"""BEGIN;
INSERT INTO ai.prompts (prompt_version, system_text, output_schema, text_md5)
VALUES ('{version}', {dollar_quote(system_text)}, {dollar_quote(schema)}::jsonb, '{md5}')
ON CONFLICT (prompt_version) DO NOTHING;
DO $check$
BEGIN
    IF (SELECT text_md5 FROM ai.prompts WHERE prompt_version = '{version}') <> '{md5}' THEN
        RAISE EXCEPTION 'prompt {version} is already stored with a different text: the guide or the instructions changed. Add a new version (prompts/label_postings_vN.md) instead of editing {version}.';
    END IF;
END
$check$;
COMMIT;
SELECT prompt_version, length(system_text) AS characters, text_md5, created_at FROM ai.prompts ORDER BY created_at;""")


if __name__ == "__main__":
    main()
