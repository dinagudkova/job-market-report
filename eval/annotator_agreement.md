# Model suggestions vs. human labels

Model: claude-opus-5-5. Human labels: `eval/labels.csv`.

## Agreement on postings labeled without suggestions

53 postings (dev and English test, labeled by hand before seeing any suggestion).

| Field | All | German texts | English texts |
|---|---|---|---|
| german_requirement | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| german_level | 98% (52/53; 95% CI 90–100%) | 100% (20/20; 95% CI 84–100%) | 97% (32/33; 95% CI 85–99%) |
| experience_years_min | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| seniority | 96% (51/53; 95% CI 87–99%) | 100% (20/20; 95% CI 84–100%) | 94% (31/33; 95% CI 80–98%) |
| workplace | 96% (51/53; 95% CI 87–99%) | 100% (20/20; 95% CI 84–100%) | 94% (31/33; 95% CI 80–98%) |
| remote_region | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| salary_min | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| salary_max | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| salary_period | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| all fields | 91% (48/53; 95% CI 80–96%) | 100% (20/20; 95% CI 84–100%) | 85% (28/33; 95% CI 69–93%) |

### Disagreements

- german_level: `ashby:eye-security:8bebcae1-faf9-433a-a56c-c312dc770e29`: human `not_specified`, model `C1-C2`
- seniority: `jobboerse:15158-2026288047-S`: human `not_specified`, model `mid`
- seniority: `greenhouse:sumup:8917598002`: human `senior`, model `mid`
- workplace: `greenhouse:sumup:8899634002`: human `onsite`, model `hybrid`
- workplace: `greenhouse:sumup:8729773002`: human `onsite`, model `hybrid`

## Postings labeled with suggestions

47 postings reviewed; the reviewer changed at least one field in 2 of them and 2 of 423 field values in all.

| Field | Changed |
|---|---|
| german_requirement | 0 |
| german_level | 0 |
| experience_years_min | 0 |
| seniority | 2 |
| workplace | 0 |
| remote_region | 0 |
| salary_min | 0 |
| salary_max | 0 |
| salary_period | 0 |
