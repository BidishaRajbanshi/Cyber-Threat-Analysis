# BACKEND_AUDIT.md — Flask API, Services, Jobs, Tooling

**Scope:** `backend\` (app, routes, services), `run.py`, `run_pipeline.py`, `*.ps1`, `database\`, `queries\`, `tools\`, `.env.example`, `requirements.txt`
**Date:** 2 December 2026 · read-only

---

## 1. Endpoint Inventory (37 routes, `backend\routes\api.py`)

| # | Method & Path | Handler (line) | Behavior | Issues |
|---|---|---|---|---|
| 1 | GET `/api/health` | `:33` | status + `storage.health()` + job status | **B-012** `connected:true` when Mongo down; **B-004** feeds frontend crash |
| 2 | GET `/api/datasets` | `:47` | discovers CSVs, merges stored `rows_exact` | R-024 `ready:true` on empty dir |
| 3 | POST `/api/datasets/upload` | `:53` | multipart save+validate | **B-022** write-before-size-check, no rollback, HTML 413 |
| 4 | GET `/api/datasets/preview` | `:59` | head-N read | OK (name-matched, no traversal) |
| 5 | GET `/api/overview` | `:65` | artifact or `ready:false` | OK |
| 6 | POST `/api/analyze` (= `/api/pipeline/run`) | `:71-72` | starts job | **B-020** live-dict race, no cross-process dedupe |
| 7 | GET `/api/pipeline/status` | `:88` | job list | stale `running` ghosts (B-020c) |
| 8 | GET `/api/pipeline/status/<id>` | `:82` | job detail + traceback | R-004 path leakage in tracebacks |
| 9 | GET `/api/attacks` | `:92` | artifact | OK |
| 10 | GET `/api/threats` | `:96` | artifact | B-017 (non-max risk) upstream |
| 11 | GET `/api/bigdata` | `:100` | stage/benchmark/graphx artifact | — |
| 12 | GET `/api/bigdata/operations` | `:104` | 42-op catalogue | `ready:true` always (B-028) |
| 13 | GET `/api/bigdata/operations/status` | `:127` | engine status | `ready:true` always, no probes (B-028) |
| 14 | POST `/api/bigdata/operations/run` | `:130` | runs ops on mongo/cassandra/spark/graphx | B-011/B-021/B-028; 500 instead of 409 without Java |
| 15 | GET `/api/eda` | `:148` | EDA artifact | B-026 upstream |
| 16 | POST `/api/eda/run` | `:152` | recompute EDA | — |
| 17 | GET `/api/preprocessing` | `:158` | artifact | B-019 upstream (`original_rows`) |
| 18 | POST `/api/preprocessing/run` | `:165` | recompute | — |
| 19 | GET `/api/ml/config` | `:173` | static config | `ready:true` always (cosmetic) |
| 20 | GET `/api/ml/evaluations` | `:178` | audited artifact | — |
| 21 | POST `/api/ml/evaluations/run` | `:183` | **blocking** full audit (~417 s) | no job/async; HTTP timeout risk |
| 22 | GET `/api/classification` | `:193` | artifact | B-015 legacy leakage path |
| 23 | POST `/api/classification/run` | `:198` | legacy retrain | B-015; **unused by frontend** (B-006) |
| 24 | GET `/api/regression` | `:208` | artifact | B-013 target proxy upstream |
| 25 | POST `/api/regression/run` | `:213` | legacy retrain | unused by frontend (B-006) |
| 26 | GET `/api/anomalies` | `:223` | artifact | B-025 severity upstream |
| 27 | POST `/api/anomalies/run` | `:228` | recompute | — |
| 28 | GET `/api/queries` | `:236` | views+samples+history | 409 when parquet missing ✅ |
| 29 | POST `/api/queries` | `:244` | execute SQL | **B-014 file read**; B-024 TypeError→500 |
| 30 | POST `/api/queries/export` | `:256` | CSV download | B-024; B-014 |
| 31 | GET `/api/reports` | `:271` | alias | — |
| 32 | GET `/api/reports/export` | `:276` | whitelisted CSV/JSON | **B-023a** FileNotFoundError→500 (should 409) |
| 33 | POST `/api/reports/pdf` | `:289` | ReportLab PDF | **B-023c** filename race; absolute claims in prose (R below) |
| 34 | GET `/api/reports/list` | `:304` | alias | — |
| 35 | GET `/api/reports/file/<path:filename>` | `:309` | serve report | traversal-safe ✅ but **unused by frontend** (B-005) |

Route count in code: 37 decorators. Docs: `api.md` omits 4 (`/api/analyze`, `GET /pipeline/status`, `/api/reports`, `/api/reports/file`); `CONTRACTS.md` omits 4 (`/api/ml/evaluations`, its `/run`, list-form status, `/reports/file`). **No phantom endpoints — only under-documentation.**

---

## 2. Correctness Bugs (cross-reference to BUG_REGISTER)

Full details in `BUG_REGISTER.md`. Backend-specific confirmed issues:

- **B-001/B-002** — `pipeline.py:203-206` TypeError chain: pipeline jobs always end `failed`; advanced artifacts never regenerate in-pipeline. *(This is the single most important backend defect: the shipped success log came from different source.)*
- **B-012** — `mongo_client.py:204-211` false `connected:true`.
- **B-020** — `job_service.py:22` live dict returned outside lock (potential 500), `_persist` inside lock rewrites 4.4 MB `store.json` per tick, ghost `running` jobs, no cross-process dedupe.
- **B-021** — `operations_service.py:439-462` stops a shared `getOrCreate()` Spark session it may not own; leak on early exception.
- **B-022** — `data_service.py:55-69` upload size checked after write; `app.py:14` 2 GiB cap; HTML 413.
- **B-023** — `api.py:276-286` missing `FileNotFoundError` → 500; `report_service.py:78` stat race; `:128-135` 1-second PDF filename collision, non-atomic write.
- **B-024** — `api.py:23-30` mapper lacks `TypeError` → 500 on bad `limit`.
- **B-028** — `operations_service.py:328,330-334,379-382,390,397-406` status defaults to `"completed"`, wrong “not configured” message when Mongo *was* configured, `ready:true` unconditional.
- **B-029** — `mongo_client.py:102-133` whole-store rewrite per upsert; `query_engine.py:318-329` & `operations_service.py:409-422` unlocked read-modify-write → lost history entries.
- **B-031** — `stop.ps1:13-17` kills by stale PID without identity check.
- **R-001/R-002** — no auth anywhere; `0.0.0.0` default (`config.py:99`); CORS wildcard fallback (`app.py:15-16`).

---

## 3. Error-Handling Matrix (verified behavior)

| Situation | Actual behavior | Verdict |
|---|---|---|
| Analysis artifact missing/corrupt | 200 `ready:false` + empty state | ✅ honest |
| Curated Parquet missing | 409 `NOT_READY` | ✅ |
| Spark fails | job `failed` + traceback; CLI exit 1 | ✅ (except B-001 always fails) |
| GraphX fails | pipeline continues, `graphx_results.json` = `skipped/failed` | ✅ graceful — but **overwrites last good result** (R-017) |
| Mongo absent | `file-fallback`, labelled | ✅ |
| Mongo configured but down | degrades, but `connected:true` | ❌ B-012 |
| Cassandra disabled | `not_configured` per-op failures | ✅ |
| Cassandra connected | fabricated benign/malicious columns | ❌ B-011 |
| Bad SQL | 422 + verbatim DuckDB error | ✅ |
| SQL file-read probe | **executes** | ❌ B-014 |
| Non-JSON errors | only 404/500 are JSON; **413/405/400 are HTML** | ❌ contradicts `api.md:6` |
| Storage persist failure | swallowed everywhere (job_service, advanced_service, operations_service) | ⚠ invisible failures |

---

## 4. Data Ingestion & Cleaning (`bigdata\`)

### Pipeline stages (code-verified)
`ingest.py` discover(8 CSVs, incl. `data\uploads\` — B-030) → `preprocess.py` canonicalize → alias unify → label normalize (dash-byte repair) → inf/nan token count (batches of 100 cols) → single cast pass → `fillna(0)` → `dropDuplicates(79 cols minus provenance)` → validate (label/port/packets/duration) → derive endpoints/signature/`is_malicious` → write curated Parquet (32 parts) → `analytics.py` aggregates → `graph_export.py` edges → GraphX → advanced artifacts.

### Documented claims vs code (verified against raw bytes)
| Claim | Verdict |
|---|---|
| 79 columns, identical headers, no IP/Timestamp/Protocol/Flow ID | ✅ verified on all 8 raw files |
| `Fwd Header Length` duplicated → `…34`/`…55`, both retained | ✅ verified in Parquet schema |
| Doc says positions “36 and 56” | ❌ actual **35 and 56** (B-036) |
| “occasional blanks” in data | ❌ **0 blank fields** exist; only 5,734 inf/nan tokens (B-036) |
| “Cross-day identical flows are retained” (`algorithms.md:12`) | ❌ **false** — dedup key excludes `day`; 31,622 distinct rows span >1 day and collapse arbitrarily (B-018) |
| Raw 2,830,743 → clean 2,522,255 (−308,381 dup, −107 invalid, 5,734 imputed) | ✅ **independently reproduced** from raw bytes and Parquet |
| `duplicate_columns_renamed == []` | ⚠ dead code (`preprocess.py:198-200` can never fire) — honestly documented |

### Pipeline bugs
1. **B-001/002** — TypeError at final progress + swallowed `generate_all` (see above).
2. **B-018** — non-deterministic provenance attribution in dedup.
3. **B-019** — `pipeline.py:116` overwrites `rows_estimate` → `preprocessing.json.original_rows` shows clean count as raw.
4. **B-016** — `graph_export.py:136` `total_edges_before_limit` = label-triples (135,241) ≠ distinct edges (133,518).
5. **B-017** — `analytics.py:292` highest-risk card picks by `malicious_flows`, not `risk_score`.
6. **R-008** — `fillna` before dedup conflates imputation collisions with duplicates.
7. **R-005** — benchmark compares lazy CSV read vs full Parquet count → inflated 24.755× speedup.
8. **R-006** — sampling = first N rows (no shuffle/seed) for EDA/ML/medians.
9. **R-007** — `is_malicious` not in `IDENTIFIER_COLUMNS`; survived only by ranking luck (README claims “explicitly excluded” — true only under `machine_learning/`).
10. **R-019/R-020** — `read_json` swallows corruption; `preprocessing.py` publishes `0`/`[]` as `ready:true` when inputs missing.
11. **B-030** — uploads silently join the dataset and change every KPI.

---

## 5. Machine Learning & Leakage (summary; full detail in `DATA_INTEGRITY_AUDIT.md`)

**Audited path (`evaluation.py`) is clean** — verified independently:
- Leakage columns hard-excluded (`:69-72`) and absent from every selected feature set ✅
- Imputer/scaler/feature-selection fit on train only, inside `Pipeline` ✅
- Group overlap = 0, day overlap = 0, index overlap = 0, train/test fingerprint overlap = 0 ✅
- Confusion-matrix accuracy matches `accuracy_score` in all 18 model×mode×strategy combos ✅
- AUC from real `predict_proba` ✅ · `random_state=42` everywhere ✅
- **All headline metrics reproduced byte-identically** (fingerprints match) in the pinned environment ✅

**Defects:**
- **B-013** — regression target proxy `fwd_iat_total` (r=0.9996) not excluded/disclosed → R² ≈ 0.9996 is largely self-prediction.
- **B-015** — legacy `/api/classification|regression|anomalies` path: full-sample label-informed feature selection; `is_malicious` exclusion not enforced.
- **B-025** — anomaly `MEDIUM` severity unreachable; imputation fit scope undisclosed.
- **B-036** — `testing.md`/`api.md` cite stale R² 0.998771 / RMSE 1,104,081 contradicting current artifacts (0.999570 / 657,759).
- **R-014** — sklearn `>=1.6,<2` unpinned: system 1.7.2 reproduces 0.998 vs 0.997867 published.

---

## 6. DuckDB Query Layer (`queries\query_engine.py`)

**Correct:** prefix allow-list (`select|with|explain|describe|show|pragma`), single-statement, `;` rejected, identifier regex, LIMIT wrapper (`cap ≤ 5000`), missing-column preflight with honest `available:false`, history capped at 25, all 15 samples executed live (13 real results + 2 honest `missing_columns`), `flows`=87 visible columns (all-null IPs hidden dynamically), `graph_edges` matches `edges.csv` header exactly.

**Defects:**
- **B-014** — `read_csv_auto('…')` / `read_text` / `parquet_scan` / `glob` reachable → arbitrary local file read over an unauthenticated endpoint (verified live).
- **B-024** — `int(limit)` TypeError → 500.
- Minor: `truncated` false-positive when result == cap (`:298`); `_source_table()` mislabels provenance for `PRAGMA`/`WITH` (`:271-273`).

---

## 7. Database Layer (`database\`)

| Component | Assessment |
|---|---|
| `mongo_client.py` | Honest fallback construction ✅; `health().connected` semantics wrong (**B-012**); whole-store rewrite per upsert + unlocked side writers (**B-029**); corrupt store silently = empty; `Tuple` annotation unimported (harmless, `__future__ annotations`) |
| `cassandra_client.py` | Status honesty good when disabled (`not_configured`/`driver_missing`) ✅; **B-011** fabricates `benign=0/malicious=count` per day when connected; driver **not installed** in `.venv` (listed in requirements) |
| `operations_service.py` | 42 real catalogue ops (10 Mongo / 11 Cassandra / 11 Spark / 10 GraphX — counts verified) ✅; each op returns labelled failure when backend absent ✅; **B-021** Spark session ownership; **B-028** status/ready semantics; 29 KB, no unit tests |
| `storage\store.json` (4.4 MB) | Real computed data (sampled structure verified); contains foreign `bibha` paths and one stale `running` job record |

**Honesty verdict:** No endpoint *claims* Mongo/Cassandra success through fabricated rows in the current shipped state (Cassandra disabled, Mongo unset → `file-fallback` labelled). The two landmines are B-011 (would fabricate on connect) and B-012/B-028 (would over-claim connectivity).

---

## 8. Dependencies & Configuration

| Item | Finding |
|---|---|
| **Python env** | **B-003: broken.** `.venv` launcher → missing bibha interpreter; system Python 3.13.3 lacks `pyspark/duckdb/pymongo/dotenv/cassandra`. `.venv\site-packages` itself contains pyspark/duckdb/pymongo/flask/sklearn (91 dirs) but `cassandra` driver absent. |
| `requirements.txt` | All project imports covered ✅; `requests`+`scipy` pinned but unused; `cassandra-driver` listed, not installed; sklearn range too loose (R-014); no lockfile |
| `.env | **absent**; only `.env.example` with **foreign `DATA_DIR`** (bibha OneDrive) — B-003. Default path in `config.py:44-49` resolves correctly here (verified: sibling `MachineLearningCVE` with 8 CSVs) |
| Java | Required for Spark+GraphX; `setup.ps1:38-42` only warns if missing; version requirement documented inconsistently (8 vs 8/11/17) (R-016) |
| Windows helpers | `hadoop\bin\winutils.exe`+`hadoop.dll` present ✅ |
| Scripts | `setup.ps1` reuses broken venv (B-003d), copies foreign `.env`; `start.ps1` hardcodes ports/URLs (B-031); `stop.ps1` stale-PID kill (B-031); `run.py` duplicates `app.py` |
| `.gitignore` | Excludes **all** computed artifacts + bundled sbt jar; misses `dev_servers.json` (B-032) |
| Secrets | None committed ✅; no `.env` present ✅ |

---

## 9. Tests (`tests\` — 34 functions, verified count)

| File | Count | What it asserts |
|---|---|---|
| `test_api.py` | 17 | contract keys on analysis/advanced endpoints, health, 404 JSON, upload rejection, query engine real SQL + missing-column honesty, bigdata ops counts/status/engine validation, mongo labelled backend, preview validation, analyze alias |
| `test_core.py` | 7 | atomic JSON roundtrip, mongo fallback upsert/find/aggregate, cassandra honest-when-disabled, `human_bytes`, `safe_name`, supplied-median matrix |
| `test_ml_evaluation.py` | 10 | binary/multiclass encoding incl. unseen classes, matrix-derived positive metrics, metric-consistency/orientation detection, split disjointness + group integrity, training-only feature selection metadata, fingerprint overlap, per-class flags, pipeline imputer isolation, unseen-day day-disjoint verification |

**Quality:** real assertions, not smoke tests ✅. `.pytest_cache/lastfailed` shows **1 stale failure** (`test_binary_and_multiclass_encoding_reports_unseen_classes`); no recorded green run **on this machine** (R-030) — suite cannot currently run at all (B-003).

**Coverage gaps (no tests exist for):**
- `bigdata/preprocess.py`, `ingest.py`, `pipeline.py` (the TypeError B-001 would have been caught), `analytics.py`, `graph_export.py`, `benchmark.py`
- `queries/query_engine.py` unit level (validation/limit/truncated logic — only via API contract)
- `backend/services/*` (job_service races, data_service upload limits, report_service whitelist/PDF)
- `database/operations_service.py` (42 ops untested)
- GraphX Scala (no scripted test; only manual smoke edges CSV)
- Frontend: **zero** tests, zero lint (R-028)
- `tools/verify_artifacts.py` itself has bugs (B-027) and is untested

---

## 10. Tooling

| Tool | Assessment |
|---|---|
| `tools\verify_artifacts.py` (21 KB) | Genuinely recomputes matrix/accuracy/AUC/fingerprint/leakage invariants — not a rubber stamp ✅; but **B-027**: validates only the last strategy, latent `NameError`/`TypeError` on edge-case artifacts; requires `ml_evaluations.json` the pipeline can't currently produce (B-002) |
| `tools\smoke_one_file.py` | Real single-file Spark smoke; needs Java; clean `spark.stop()` in finally ✅ |
| `tools\generate_advanced_artifacts.py` | Correct 3-arg callback (contrast B-001) but does **not** produce `ml_evaluations.json` (B-002) |
| `run_pipeline.py` | Correct failure → exit 1; currently would hit B-001 |

---

## 11. Security Posture (backend)

- ❌ No authn/authz on any of 37 routes (R-001)
- ❌ Default bind `0.0.0.0` + Werkzeug dev server (R-001)
- ❌ SQL local-file read (B-014)
- ❌ 2 GiB upload cap, write-before-check (B-022)
- ⚠ CORS wildcard fallback (R-002)
- ⚠ Traceback path disclosure (R-004)
- ✅ Path traversal: upload/preview/export/report-file all correctly guarded (verified)
- ✅ No secrets committed
- ✅ SQL DML blocked; only read-only views exist in the connection

---

## 12. Top Backend Fix Order (preview; full plan in IMPLEMENTATION_ROADMAP.md)

1. **B-003** environment repair (venv + `.env.example` path) — everything else depends on it
2. **B-001/B-002** pipeline TypeError + advanced-artifact generation
3. **B-014** SQL file-read deny-list + bind localhost by default (R-001)
4. **B-020/B-021** job-service races + Spark session ownership
5. **B-012/B-011/B-028** status-honesty fixes (explicit brief requirement)
6. **B-022/B-023/B-024** HTTP error-contract fixes (JSON 413/405/400, 409 instead of 500)
7. **B-015/B-013** legacy ML leakage + regression target proxy
8. **B-019/B-016/B-017** artifact-number corrections
9. Test gaps: add pipeline/preprocess/query-engine/job-service unit tests
10. Docs (B-036) regenerated from current artifacts
