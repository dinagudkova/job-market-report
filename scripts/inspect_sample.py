"""Show the structure of a saved API response (JSON or XML) without guessing field names.

For every field path it prints: how often it is filled, its types and a short example.
Long texts (job descriptions) are cut to a preview, so the output is safe to paste into a chat.

Usage (from the repository root):
    python3 scripts/inspect_sample.py samples/ashby_eye-security.json
    python3 scripts/inspect_sample.py --count samples/*      # postings per file
"""

import json
import sys
import xml.etree.ElementTree as ET
from collections import defaultdict

PREVIEW = 70


def preview(value):
    text = " ".join(str(value).split())
    if len(text) > PREVIEW:
        return f"{text[:PREVIEW]}… ({len(str(value))} chars)"
    return text


def new_stats():
    return {"filled": 0, "empty": 0, "types": set(), "example": None}


def collect_json(obj, path, stats):
    s = stats[path]
    s["types"].add(type(obj).__name__)
    empty = obj is None or obj == "" or obj == [] or obj == {}
    if empty:
        s["empty"] += 1
    else:
        s["filled"] += 1
    if isinstance(obj, dict):
        for key, value in obj.items():
            collect_json(value, f"{path}.{key}" if path else key, stats)
    elif isinstance(obj, list):
        if s["example"] is None:
            s["example"] = f"list, len={len(obj)}"
        for item in obj:
            collect_json(item, f"{path}[]", stats)
    elif not empty and s["example"] is None:
        s["example"] = preview(obj)


def collect_xml(elem, path, stats):
    path = f"{path}/{elem.tag}" if path else elem.tag
    s = stats[path]
    s["types"].add("element")
    text = (elem.text or "").strip()
    if text or len(elem):
        s["filled"] += 1
    else:
        s["empty"] += 1
    if text and s["example"] is None:
        s["example"] = preview(text)
    for name, value in elem.attrib.items():
        a = stats[f"{path}@{name}"]
        a["types"].add("attribute")
        a["filled"] += 1
        if a["example"] is None:
            a["example"] = preview(value)
    for child in elem:
        collect_xml(child, path, stats)


def load(file):
    with open(file, "rb") as f:
        raw = f.read()
    head = raw.lstrip()[:1]
    if head in (b"{", b"["):
        return "json", json.loads(raw)
    if head == b"<":
        return "xml", ET.fromstring(raw)
    raise ValueError(f"neither JSON nor XML, starts with {raw[:60]!r}")


def count_postings(kind, data):
    """Largest list of objects (JSON) or most repeated child of the root (XML)."""
    if kind == "json":
        best = 0
        candidates = [data] + (list(data.values()) if isinstance(data, dict) else [])
        for value in candidates:
            if isinstance(value, list) and value and isinstance(value[0], dict):
                best = max(best, len(value))
        return best
    tags = defaultdict(int)
    for child in data:
        tags[child.tag] += 1
    return max(tags.values()) if tags else 0


def main(argv):
    if len(argv) >= 2 and argv[0] == "--count":
        for file in argv[1:]:
            try:
                kind, data = load(file)
                print(f"{count_postings(kind, data):>5}  {file}")
            except Exception as e:  # noqa: BLE001 - show any problem per file and go on
                print(f"ERROR  {file}: {e}")
        return
    if len(argv) != 1:
        print(__doc__)
        sys.exit(1)

    kind, data = load(argv[0])
    stats = defaultdict(new_stats)
    if kind == "json":
        collect_json(data, "", stats)
    else:
        collect_xml(data, "", stats)

    print(f"{argv[0]}: {kind}, {count_postings(kind, data)} postings")
    print(f"{'path':<55} {'filled':>6} {'empty':>6}  {'type':<12} example")
    for path, s in stats.items():
        if not path:
            continue
        types = ",".join(sorted(s["types"]))
        print(f"{path:<55} {s['filled']:>6} {s['empty']:>6}  {types:<12} {s['example'] or ''}")


if __name__ == "__main__":
    main(sys.argv[1:])
