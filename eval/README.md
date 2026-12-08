# Evaluation of the AI step

How well does the AI label job postings? A person labels a fixed sample by hand, the AI labels the
same postings, and accuracy is counted per field.

| File | What it is |
|---|---|
| `labeling_guide.md` | Rules for every field. The same rules go into the AI prompt. |
| `sample.csv` | The 100 postings of the evaluation sample (keys only, no texts): 30 `dev` for writing the prompt, 70 `test` for the final score. Picked by `sql/eval/export_eval_sample.sql`. |
| `labeling_tool.html` | Local page for labeling: shows each posting with marker words highlighted, values are picked from lists, exports `labels.csv`. |
| `labels.csv` | The reference labels. `label_source`: `human` (labeled by hand, no suggestions) or `model_checked` (a model suggestion reviewed and corrected by hand); `changed_fields`: the fields the reviewer changed. |
| `annotator_agreement_raw.md`, `annotator_agreement.md` | How often the model suggestions agree with the hand labels (`scripts/compare_labels.py`): first comparison, and after the disagreements were reviewed. |

Job texts are not stored in the repository: they stay in the local database and in the export
`samples/eval_sample.csv`, which git ignores.

## Labeling

```bash
# from the repository root
docker compose exec -T postgres sh -c 'psql -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
  < sql/eval/export_eval_sample.sql > samples/eval_sample.csv   # once; the sample is then fixed
python3 -m http.server 8765 --bind 127.0.0.1
# open http://127.0.0.1:8765/eval/labeling_tool.html and choose samples/eval_sample.csv
```

Progress is kept in the browser. "Скачать labels.csv" saves the finished labels; put the file in
`eval/labels.csv`. "Загрузить labels.csv" continues from a saved file.

## How the reference labels were made

All 100 postings were labeled by the author. German is not the author's first language, so for
German texts a model served as a reading aid:

| Postings | How |
|---|---|
| 30 `dev` | by hand |
| 23 `test`, English text | by hand, without suggestions |
| 47 `test`, German text | by hand, with suggestions: a model (`scripts/suggest_labels.py`, Claude Opus 5.5, rules from `labeling_guide.md`) proposed a value for every field with the supporting quote and its Russian translation; the author read every posting and set every value |

The model also labels the 53 postings labeled without suggestions. Its agreement with them
(`annotator_agreement.md`) shows how far the suggestions can be trusted.

The first comparison (`annotator_agreement_raw.md`) was saved before any label was changed. Then
every disagreement was reviewed against the guide: hand labels were corrected where the guide
supports the model, and the guide was clarified where it was ambiguous (07.12). Only disagreements
were reviewed, so mistakes the person and the model share stay in the reference. Some clarifications
came from `test` postings, and the AI prompt uses the same guide: a small leak, noted here.

Limitation: suggestions shown while labeling can pull the labels toward them, and the AI step being
evaluated is also a Claude model, so a mistake both make could go unnoticed in the German postings.
That is why the score on the 23 English test postings, labeled with no suggestions, is reported
separately.

```bash
# ANTHROPIC_API_KEY in .env (see .env.example)
python3 scripts/suggest_labels.py --limit 1   # one posting, to check the answer
python3 scripts/suggest_labels.py             # the rest; re-run to retry skipped ones
python3 scripts/compare_labels.py > eval/annotator_agreement.md
```

The suggestions (`samples/eval_suggestions.jsonl`) contain quotes from the postings and stay out of git.

## Results: AI labeling, prompt v1 (08.12.2026)

The AI step (n8n workflow `workflows/ai_labeling.json`, prompt `prompts/label_postings_v1.md` +
`labeling_guide.md`, structured outputs) was scored with `scripts/score_ai_labels.py`; every run is
in `ai_runs.csv`. The model for the daily run (Claude Haiku 5.5) was chosen on `dev` before `test`
was scored; `test` was scored once.

| | Haiku 5.5 | Sonnet 5.5 |
|---|---|---|
| `dev`, all fields right (30 postings) | 100% (89–100) | – |
| `test`, all fields right (70 postings) | **89%** (79–94) | 87% (77–93) |
| `test`, German texts (47) | 85% (72–93) | 83% (70–91) |
| `test`, English texts (23, reference labeled with no suggestions) | 96% (79–99) | 96% (79–99) |
| `test`, single fields | 96–100% | 94–100% |
| cost per 1000 postings, list prices | **$1** | $15 |

95% confidence intervals (Wilson) in brackets. The larger model is not better here, so the daily run
uses the model that costs 15 times less. `dev` is at 100% because the guide was clarified on its
hard cases; the `test` score is the one to quote.

Where the AI disagrees with the reference on `test` (Haiku: 10 field values in 8 postings):

- **Remote or hybrid** (3 postings): benefits like "EU Remote Working", "im Büro oder von zuhause, du
  entscheidest" or a "work from home budget". "EU Remote Working" in consulting firms often means
  working from another EU country for some weeks a year, so the guide's own example may be wrong
  here; it is left as is, because changing the reference after seeing the AI answers would bend the
  score toward the AI.
- **Seniority without a standard word** (2): "Fachexpert:in", "(Senior-Level)" inside the text.
- **Experience with an alternative** (1): "at least 3 years; 2 with
  logistics experience".
- **German "fluent or willing to learn"** (1): reference `nice_to_have`, both models `required`.
- **Contradiction caught by the check** (1): German level missing although German is mentioned;
  the row was saved as `needs_review`, as designed.

These cases are candidates for prompt v2. A new prompt version must be tuned on `dev` and scored on
postings it has not seen; the current `test` set has now been looked at in detail.
