# Evaluation of the AI step

How well does the AI label job postings? A person labels a fixed sample by hand, the AI labels the
same postings, and accuracy is counted per field.

| File | What it is |
|---|---|
| `labeling_guide.md` | Rules for every field. The same rules go into the AI prompt. |
| `sample.csv` | The 100 postings of the evaluation sample (keys only, no texts): 30 `dev` for writing the prompt, 70 `test` for the final score. Picked by `sql/eval/export_eval_sample.sql`. |
| `labeling_tool.html` | Local page for labeling: shows each posting with marker words highlighted, values are picked from lists, exports `labels.csv`. |
| `labels.csv` | The hand labels (ground truth). |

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
