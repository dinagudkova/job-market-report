# Labeling guide

Ground truth for measuring the AI step (stage 1, steps 1.5–1.7). A person labels every posting in
`eval/sample.csv` by hand; the AI labels the same postings with the same rules; accuracy is counted
per field. The AI prompt uses this guide too, so the rules must stay the same for both.

Sample: 100 postings (all role families, duplicates left out), picked on 07.12.2026 by
`sql/eval/export_eval_sample.sql`. `dev` (30) is used while writing the prompt; `test` (70) only
for the final score, so the prompt is never tuned on it.

## General rules

1. **Label only what the text says.** No guessing from company, industry or the language the ad is
   written in. If the text does not say it, use `not_specified` / `not_mentioned` / empty.
2. **The text is the title plus the description.** Benefits and "about us" count too: work format
   is often only in the benefits list.
3. **Watch for look-alikes** (all seen in the sample):
   - "1 month sabbatical after 3 years of service", "25 years of pharmaceutical expertise" → not experience
   - "Deutschland-Ticket", "deutschlandweit", "in Deutschland" → not the German language
   - "L&D budget of €2000", "Gehaltsumwandlung", "Gehaltsvorstellung" → not a salary
   - "in der Cloud, on premise oder hybrid" → hybrid infrastructure, not work format
4. **If the text contradicts itself, take the more specific statement** ("C1" beats "gute Deutschkenntnisse").
5. **If the text gives a range of levels, take the lower one**: "native or near native" → `C1-C2`,
   "(Senior)" in brackets → `mid` (unless the text names the level plainly, see seniority), "3-5 years" → `3`.
6. **If you are unsure, still choose and write why in `comment`.** Comments help fix this guide.

## Fields

### german_requirement
| Value | When | Examples |
|---|---|---|
| `required` | German is a requirement | "sehr gute Deutschkenntnisse", "Du beherrschst Deutsch verhandlungssicher", "fluency in German and English", "w/ German" in the title |
| `nice_to_have` | German is a plus | "German is a plus", "Deutschkenntnisse von Vorteil", "wünschenswert", "ideally"; German as one of several languages to choose from ("Dutch and/or German required") |
| `not_mentioned` | no statement about German | also for ads written in German that never mention the language |

### german_level
Only when `german_requirement` is not `not_mentioned`; otherwise leave empty.

| Value | Examples |
|---|---|
| `A1-A2` | "Grundkenntnisse", "basic knowledge of German" |
| `B1-B2` | "gute Deutschkenntnisse", "good German", "conversational", "B2" |
| `C1-C2` | "sehr gut", "fließend", "verhandlungssicher", "fluent", "business fluent", "C1" |
| `native` | "Muttersprache", "native" |
| `not_specified` | German is mentioned without a level ("Deutschkenntnisse") |

### experience_years_min
A whole number, or empty.
- "3+ years", "at least 3 years", "mindestens 3 Jahre" → `3`
- a range "3-5 Years", "2–4 Jahre" → the lower number: `3`, `2`
- "more than 6 years" → `6`
- "mehrjährige Erfahrung", "several years", "erste Erfahrung", "Berufserfahrung" without a number → empty
- several numbers: overall experience wins; if there are only per-skill numbers ("3 years SQL,
  5 years Python"), take the highest; if it depends on the degree ("3 years with a Master's,
  5 with a Bachelor's"), take the lowest

### seniority
From the title first; from the text only if the title has no level and the text names one
("you join as a senior engineer").

| Value | Examples |
|---|---|
| `intern_student` | Werkstudent, Working Student, Intern, Praktikum, Trainee, Doktorand, thesis |
| `junior` | Junior, Entry level, Berufseinsteiger |
| `mid` | Mid-level, Professional, "(Senior)" in brackets (open to mid and senior: label the lower), unless the text names the level plainly ("Business Analyst (Senior)" + "As a Senior Business Analyst" → `senior`) |
| `senior` | Senior, Expert / Experte |
| `lead` | above senior, people lead or individual contributor: Lead, Staff, Principal, Architect, Head of, Teamleitung, Director (added 07.12 after the dev labels: Architect and Staff go here) |
| `not_specified` | no level in title or text; several levels at once ("all seniorities", "all levels"); do **not** derive it from the years of experience |

### workplace
| Value | When | Examples |
|---|---|---|
| `remote` | fully remote, office optional | "100 % im Homeoffice", "fully remote", "EU Remote Working" |
| `hybrid` | part office, part home | "hybrid work model", "bis zu 60 % mobiles Arbeiten", "Homeoffice möglich", "#LI-Hybrid", "work remotely, in person when it matters", "flexible Arbeitsorte", "work flexibly and remotely" + offices |
| `onsite` | office only or mainly | "vor Ort", "on-site", "Präsenz", "no remote", "office first" / "office-first setup" when no home days are named |
| `not_specified` | nothing about it | |

### remote_region
Only when `workplace` is `remote`; otherwise leave empty.
`germany` ("innerhalb Deutschlands", "deutschlandweit"), `eu` ("EU", "Europe", "CET ± 2 h"),
`worldwide` ("anywhere"), `other`, `not_specified`.

### salary_min, salary_max, salary_period
Numbers in euros as written, without thousands separators; `salary_period` is `year`, `month` or `hour`.
- "between EUR45,000 and EUR55,000" → `45000`, `55000`, `year`
- "ab 60.000 €" → min `60000`, max empty
- "bis 70k" → min empty, max `70000`
- one number → min = max
- tariff without numbers ("Entgeltgruppe K des Tarifvertrages", "TV-L E13") → all empty, note it in `comment`
- "competitive compensation", "marktgerechtes Gehalt" → all empty
- not in euros → fill in the numbers and write the currency in `comment`

Clarified on 07.12 after comparing the hand labels with the model suggestions: "office first",
"in person when it matters", "flexible Arbeitsorte", "(Senior)" with a plain level in the text,
"all seniorities", "Dutch and/or German".

### comment
Free text: doubts, contradictions, anything the rules above do not cover.
