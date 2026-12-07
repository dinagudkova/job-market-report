# Model suggestions vs. human labels

Model: claude-opus-5-5. Human labels: `eval/labels.csv`.

## Agreement on postings labeled without suggestions

53 postings (dev and English test, labeled by hand before seeing any suggestion).

| Field | All | German texts | English texts |
|---|---|---|---|
| german_requirement | 98% (52/53; 95% CI 90–100%) | 100% (20/20; 95% CI 84–100%) | 97% (32/33; 95% CI 85–99%) |
| german_level | 98% (52/53; 95% CI 90–100%) | 100% (20/20; 95% CI 84–100%) | 97% (32/33; 95% CI 85–99%) |
| experience_years_min | 96% (51/53; 95% CI 87–99%) | 90% (18/20; 95% CI 70–97%) | 100% (33/33; 95% CI 90–100%) |
| seniority | 89% (47/53; 95% CI 77–95%) | 85% (17/20; 95% CI 64–95%) | 91% (30/33; 95% CI 76–97%) |
| workplace | 83% (44/53; 95% CI 71–91%) | 80% (16/20; 95% CI 58–92%) | 85% (28/33; 95% CI 69–93%) |
| remote_region | 96% (51/53; 95% CI 87–99%) | 95% (19/20; 95% CI 76–99%) | 97% (32/33; 95% CI 85–99%) |
| salary_min | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| salary_max | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| salary_period | 100% (53/53; 95% CI 93–100%) | 100% (20/20; 95% CI 84–100%) | 100% (33/33; 95% CI 90–100%) |
| all fields | 68% (36/53; 95% CI 55–79%) | 60% (12/20; 95% CI 39–78%) | 73% (24/33; 95% CI 56–85%) |

### Disagreements

- german_requirement: `ashby:eye-security:8bebcae1-faf9-433a-a56c-c312dc770e29`: human `required`, model `nice_to_have`
- german_level: `ashby:eye-security:8bebcae1-faf9-433a-a56c-c312dc770e29`: human `not_specified`, model `C1-C2`
- experience_years_min: `jobboerse:15835-00090300614001-S`: human `∅`, model `5`
- experience_years_min: `jobboerse:15794-470097_49864-1-S`: human `∅`, model `3`
- seniority: `jobboerse:12811-2339259-S`: human `mid`, model `not_specified`
- seniority: `jobboerse:10001-1003800803-S`: human `mid`, model `not_specified`
- seniority: `jobboerse:12288-4996073275-S`: human `not_specified`, model `intern_student`
- seniority: `jobboerse:12288-4996082313-S`: human `not_specified`, model `intern_student`
- seniority: `jobboerse:15158-2026288047-S`: human `not_specified`, model `mid`
- seniority: `greenhouse:sumup:8917598002`: human `senior`, model `mid`
- workplace: `greenhouse:sumup:8899634002`: human `onsite`, model `hybrid`
- workplace: `jobboerse:16752-r5333-S`: human `hybrid`, model `not_specified`
- workplace: `jobboerse:10001-1003800803-S`: human `hybrid`, model `remote`
- workplace: `jobboerse:13644-311693-S`: human `remote`, model `hybrid`
- workplace: `jobboerse:15170-492646963-S`: human `not_specified`, model `hybrid`
- workplace: `jobboerse:13644-290571-S`: human `not_specified`, model `hybrid`
- workplace: `personio:denkwerk-gmbh:2668595`: human `not_specified`, model `hybrid`
- workplace: `greenhouse:sumup:8729773002`: human `onsite`, model `hybrid`
- workplace: `jobboerse:16971-497152563-S`: human `not_specified`, model `hybrid`
- remote_region: `jobboerse:10001-1003800803-S`: human `∅`, model `germany`
- remote_region: `jobboerse:13644-311693-S`: human `germany`, model `∅`

## Postings labeled with suggestions

None yet.
