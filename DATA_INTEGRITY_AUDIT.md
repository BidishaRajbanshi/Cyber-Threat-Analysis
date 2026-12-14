# DATA_INTEGRITY_AUDIT.md — Dataset, Cleaning, Artifacts & Metric Truthfulness

**Scope:** `MachineLearningCVE\` (raw), `bigdata\`+`analytics\` (pipeline), `data\` (Parquet), `results\` (artifacts), ML evaluation artifacts, documentation claims
**Date:** 2 December 2026 · read-only · raw dataset untouched

---

## 1. Verification method

Every headline figure was checked **three ways**: (a) against the raw 844 MB CSVs (newline counts, header inspection, field-level scans, row-hash dedup), (b) against the curated Parquet (row counts, group-bys, sums), (c) across result JSONs and documentation for cross-artifact consistency. ML metrics were re-derived from stored confusion matrices and, where noted, reproduced by re-running the pinned code.

**Bottom line: the reported pipeline numbers are genuine.** 2,830,743 raw → 2,522,255 clean, 83.115%/16.885%, 14 categories, and all published ML metrics reproduce exactly. The integrity problems are in **attribution, labeling, provenance, documentation and two latent fabrication paths** — not in the headline counts.

---

## 2. Raw dataset integrity (verified)

| Check | Result |
|---|---|
| Files | 8 CSVs, **884,645,759 bytes** total — matches `dataset_profile.md` byte-for-byte |
| Row counts (newline − 1) | 225,745 / 286,467 / 191,033 / 529,918 / 288,602 / 170,366 / 445,909 / 692,703 = **2,830,743** — matches `dataset_profile.md` and `overview.json` exactly |
| Schema | **79 columns**, identical order in all 8 files; every name has a leading space; `Label` last |
| Duplicate header | `" Fwd Header Length"` at 1-based **#35 and #56** — only duplicate; Spark suffixes `34`/`55` match 0-based indices ✅ (doc's “36” is wrong — B-036) |
| Absent columns | `Source IP`, `Destination IP`, `Timestamp`, `Protocol`, `Flow ID` — **confirmed absent** in all 8 files ✅ |
| Data quirks | 5,734 `inf`/`nan` text tokens, **0 blank fields** (doc's “occasional blanks” wrong — B-036); label dash-byte defect in web-attack labels (normalization handles it ✅) |
| Duplicates | Within-file exact dups: 2,633 / 72,353 / 6,888 / 26,935 / 35,630 / 6,066 / 24,065 / 81,909 (sum 256,479) + 51,902 cross-file = **308,381** — reproduces `duplicates_removed` exactly |
| Invalid rows | 115 raw rows with negative `Flow Duration` → 107 distinct after dedup = `invalid_rows_removed` ✅ (no port/label failures) |
| Change control | Raw files unmodified by the project (pipeline is read-only on `DATA_DIR`; only `data\` is written) ✅ |

---

## 3. Cleaning pipeline fidelity (`bigdata\preprocess.py`)

Stage order verified in code: canonicalize → alias unify → label normalize → inf/nan token count → cast (token→NULL) → `fillna(0)` → `dropDuplicates` → validate → derive endpoints/signature/`is_malicious`.

| Claim | Code | Verdict |
|---|---|---|
| inf/nan → null → imputed 0, counts reported | `:99-127` | ✅ (5,734 = same cells counted pre-cast *and* post-cast — `preprocessing.json` shows them side-by-side, easy to misread as 11,468; add a note) |
| Both duplicate-header columns retained | `utils.py:70-79` | ✅ verified `fwd_header_length34` + `fwd_header_length55` in Parquet |
| `duplicate_columns_renamed: []` | `preprocess.py:198-200` | ⚠ dead code (matches a name Spark never returns) — documented honestly but can never fire |
| Dedup over all 79 columns | `:130-132` | ✅ — but provenance (`day`,`source_file`, IPs) **excluded** |
| “Cross-day identical flows are retained” (`algorithms.md:12`, docstring `:49-51`) | — | ❌ **FALSE** — key excludes `day`; measured **31,622 distinct flow values occur under >1 day** (135,467 occurrences), 33,563 span >1 file. Survivor is arbitrary → per-day/per-file stats not reproducible across runs. **B-018** |
| Validation rules (label/port/packets/duration) | `:138-152` | ✅ matches `algorithms.md`; all 107 invalid are negative-duration |
| `is_malicious` target-derived column excluded from features | README:260 | ⚠ **only true under `machine_learning/`**; `analytics\features.py:90-97,115` does not exclude it — survived by ranking luck. **R-007** |
| Medians “from real sample” | `preprocessing.py:34,49-56` | ⚠ medians from **first 30,000 rows**, not random (R-006) |

**Additional pipeline integrity findings**
- **B-019** — `pipeline.py:116` overwrites raw `rows_estimate` with clean counts → `preprocessing.json.original_rows = 2,522,255` (should be 2,830,743); per-file raw counts unrecoverable after a run.
- **B-030** — `data\uploads\` joins discovery: an uploaded CSV silently changes every KPI on next run with no banner.
- **R-008** — `fillna(0)` runs *before* dedup → imputation-induced collisions counted as “duplicates removed”.
- **R-025** — PERMISSIVE read without `corruptRecordColumn`: malformed rows would become 0 with no counter (0 today).
- **R-019/R-020** — missing/corrupt `overview.json` → `preprocessing.py:141-146,178` publishes `0`/`[]` under `ready:true`; `read_json` (`utils.py:36-41`) silently returns defaults.

---

## 4. Artifact cross-consistency (verified numbers)

### 4.1 Reproduced exactly ✅
| Figure | Sources agreeing | Independent recomputation |
|---|---|---|
| 2,830,743 raw rows | `overview.json`, `pipeline_run.log`, `bigdata.json`, `dataset_profile.md` | newline count of 8 CSVs ✅ |
| 2,522,255 clean flows | `overview.json`, log, `bigdata.json`, Parquet | Parquet row count ✅ (arithmetic 2,830,743−308,381−107 ✅) |
| 308,381 dup / 107 invalid / 5,734 imputed | `overview.json:384-387` | row-hash dedup + field scan ✅ |
| 83.115% benign / 16.885% malicious | `overview.json` | Parquet: 2,096,377 / 425,878 ✅ |
| 14 attack categories (15 labels − BENIGN) | `overview.json` | ✅ |
| 47,280,991,012 bytes | `overview.json`, `attacks.json` | Parquet `sum(flow_bytes)` ✅; volume_by_label sums match ✅ |
| Day distribution (5 days, benign/malicious) | `overview.json`, `attacks.json` | Parquet groupBy matches **every value** ✅ |
| 22 sources / 53,805 destinations | `overview.json` | Parquet distinct counts ✅ |
| Top-12 ports & sources | `overview.json` vs `threats.json` vs Parquet | all rows match ✅ |
| 32 Parquet parts / 89 columns / 2,522,255 rows in processed Parquet | `data\curated`, `data\processed`, `preprocessing.json` | ✅ |
| ML metrics: 0.997867/0.999857 (random), 0.963448 (group), 0.686346/0.142634/0.811475 (unseen), 0.634795 (unseen MC), 596 anomalies, 39 cols/36 features | `evaluation_summary.json`, per-strategy files, `ml_evaluations.json`, `ml_audit.md`, `testing.md` | re-run in pinned env → **fingerprints byte-identical** ✅ |
| Confusion-matrix accuracy = `accuracy_score` in all 18 combos | per-strategy artifacts | trace/sum recomputed by hand ✅ |
| Splits: 54,118/5,882 group (0 overlap), 45,975/14,025 unseen-day (0 day/index overlap) | artifacts | recomputed ✅ |
| GraphX `vertices=3702, edges=4000, components=1` | `graphx_results.json`, `testing.md`, CONTRACTS | matches source/log ✅ |

### 4.2 Inconsistencies found ❌
| # | Inconsistency | Where | ID |
|---|---|---|---|
| 1 | `original_rows: 2,522,255` labeled as raw (real raw 2,830,743); per-file `original_rows` contradict `dataset_profile.md` | `preprocessing.json:6` ← `pipeline.py:116` | B-019 |
| 2 | `curated_partitions: 16` vs **32** actual part files (same run wrote both) | `bigdata.json:52` vs `data\curated\` | — |
| 3 | `total_edges_before_limit = 135,241` (label-triples) vs true distinct edges **133,518** | `graph_export.py:136` | B-016 |
| 4 | Threat card shows risk 64.7 while file max is 73.6 | `threats.json:583` ← `analytics.py:292` | B-017 |
| 5 | Risk formula: code `log1p(max_malicious + 1)` vs docs/JSON `log1p(max_malicious)` | `analytics.py:253` vs `threats.json:643`, `algorithms.md:41` | — |
| 6 | `eda.json` mixes full-dataset counts (BENIGN 2,096,377) with 120k-sample counts (BENIGN 97,875) unlabeled; `duplicate_rows: 0` (sample) next to `duplicates_removed: 308381` (full) | `eda.json:1576,2318,2410,374` | B-026 |
| 7 | `threats.json.attack_labels` includes `BENIGN`, inflating risk breadth term | `analytics.py:240` | R-021 |
| 8 | Stale doc figures: R² **0.998771**/RMSE **1,104,081** in `testing.md:222`+`api.md:601` vs current **0.999570/657,759**; classification example 0.996133 vs current 0.997867 | docs vs `regression.json`/`classification.json` | B-036 |
| 9 | `README:198` “39 selected features” (actually 39 columns / 36 features); `dataset_profile.md` position “36” (35) and “blanks” (none); `api.md:297` `edge_limit: 400` (4000, contradicting its own `:554`); `CONTRACTS.md:218` `metrics` key (real: `algorithms`); `frontend\README` 7/10 routes + nonexistent `frontend\.env.example` + false proxy claim | docs | B-036 |
| 10 | “Complete Monday–Thursday / Friday **source files**” claim — actually the **first 60,000 curated rows** (14,025 of 609,270 Friday rows = 2.3%) | `evaluation.py:58,485`, `ml_audit.md:163-164` | B-036 |
| 11 | `classification.json.class_distribution` = test-fold counts (sum 15,000) under a field implying full sample (60,000); top-level `features` = 78 candidates not the 36 used; `imputation_medians` now a string not numbers | `results\analysis\classification.json` ← `evaluation.py:1055,1057,1067` | — |
| 12 | Artifacts from **3 different runs** (11-25 core, 11-28 EDA/preproc, 11-29 ML) + foreign `bibha` paths baked into `preprocessing.json:4`, `bigdata.json:73`, `store.json` | `results\`, `data\` | — |
| 13 | `data\curated\README.md` “about 283 MB” vs actual 294.5 MB | README | — |
| 14 | Benchmark “24.755× CSV→Parquet speedup” compares lazy read vs full count | `benchmark.py:38-42,67` | R-005 |

---

## 5. Machine-learning integrity (leakage & truthfulness)

### 5.1 Audited evaluation path — controls verified correct ✅
- `LEAKAGE_COLUMNS = {label, is_malicious, source_endpoint, destination_endpoint, source_file, day}` excluded at fingerprinting and feature selection (`evaluation.py:69-72,195,253`) — verified **absent from all selected feature sets** across all 3 strategies × 2 tasks.
- Imputer + scaler + feature-selection RF/correlation-pruning **fit on training rows only**, re-fit per strategy (`:235-320,561-567,605,804-806`), metadata `fitted_on: "training rows only"` recorded.
- De-duplication happens **before** the split → independent check: `test_rows_with_train_fingerprint = 0` for all strategies.
- Group split: **0 group overlap, 0 index overlap** (recomputed). Unseen-day: `day_overlap=[]`, `index_overlap=0`, held-out `[Bot, DDoS, PortScan]`, `held_out_rows_excluded_from_fit=true` (recomputed).
- `accuracy_from_matrix` matches `accuracy_score` in **all 18** model×mode×strategy cells; orientation `rows=actual, columns=predicted`; transposition detector present.
- AUC from genuine `predict_proba`; multiclass OVR support-weighted with **absent classes excluded only from AUC, reported explicitly** (`omitted_test_rows`, `reason`), never silently dropped from accuracy/F1/confusion matrix.
- Unseen classes kept in matrices with negative ids; `per_class_analysis` covers all 12 labels (`unseen_in_training` recall 0, `absent_from_test` flagged).
- `random_state=42` on every stochastic model; stratification guarded.
- **Honest degradation preserved:** 99.79% → 68.63% unseen-day is published prominently in artifacts, UI and PDF. ✅ (must not be hidden — brief requirement)

### 5.2 ML defects ❌
| ID | Issue | Detail |
|---|---|---|
| **B-013** | **Regression target proxy** | `fwd_iat_total` (selected feature #1) correlates with `flow_duration` at **r = 0.9996**, equals it on ~36% of rows; single-feature linear R² = 0.998794. Headline RF R² 0.999570 is largely self-prediction. Not in `DERIVED_FEATURES` (`regression.py:24-28`), not disclosed in `ml_audit.md` or UI. |
| **B-015** | **Legacy endpoint leakage** | `/api/classification|regression|anomalies` use `common.available_features()` ← `preprocessing.json.selected_features`, produced by an RF on the **first 30k rows with the label** — overlapping both folds. Fallback excludes only `IDENTIFIER_COLUMNS`+`label`, **not `is_malicious`** → target can re-enter selection if `preprocessing.json` is missing. |
| **B-025** | Degenerate anomaly severity | `threshold = quantile(scores,0.98) ≈ 0.0`; all top-15 anomalies `HIGH`; `MEDIUM` unreachable. Legacy imputation fit on all rows, undisclosed. |
| **B-036** | Stale metrics in docs | See §4.2 #8. |
| **R-006** | Non-random sample | First 60k/30k/120k rows, no shuffle — deterministic but layout-dependent. |
| **R-012/013** | Silent split fallbacks | Group-seed search may fall back unflagged; unseen-day degrades to “most frequent day” if Friday < 100 rows with unchanged note text. |
| **R-014** | Version drift changes numbers | sklearn 1.7.2 (system) → 0.998 vs 0.997867 (pinned 1.9.1 env); only `>=1.6,<2` pinned. |

### 5.3 Fabrication check — none found in computed results
- Grep of `bigdata\`, `analytics\`, `machine_learning\`, `tools\` for the headline constants → **no hardcoded metric values in logic**.
- Only intentional frozen data: `AS_REPORTED_BASELINE` (`evaluation.py:73-93`) and `original_baseline.json`, both explicitly labeled “as reported / pre-audit” and mirrored under `baseline_comparison` with three clearly named keys — a legitimate comparison, not fabrication.
- All metrics re-derived from stored matrices and (where tested) reproduced with identical SHA-256 prediction fingerprints in the pinned environment.
- **Two latent fabrication paths exist and must be closed:** B-011 (Cassandra writes `malicious=count` for every day when connected) and B-007 (frontend `0.00%` fallbacks). Plus R-019 (zeros published as `ready:true`).

---

## 6. Graph data integrity

| Check | Result |
|---|---|
| Graph mode honesty | Vertices = `port:<dst>` + `sig:<profile>`; disclaimer displayed; **no IPs ever fabricated** ✅ (`graph_export.py`, UI banner) |
| IP mode switch | Auto-activates only if uploaded CSVs contain IP columns (`preprocess.py:71-87`) ✅ |
| Edge aggregation | Edges aggregated from real flows, capped at `GRAPH_MAX_EDGES=4000` ✅ |
| `total_edges_before_limit` | ❌ counts `(src,dst,label)` triples = 135,241, not distinct pairs = 133,518 (**B-016**) |
| Node incident sums | Edge `flows/bytes` added to **both** endpoints → node totals double-count graph-wide, undocumented (R-009) |
| Tie-break at cutoff | `orderBy(desc(flows), desc(bytes))` with no tertiary key → non-deterministic edge selection among ties (R-010) |
| GraphX | Real Scala degree/PageRank/CC/triangle-count; canonical `srcId<dstId` projection documented ✅; `max_triangles=0` is **correct but structurally inevitable** (graph is strictly bipartite `sig→port`) — algorithm untested by real data (R-018) |
| GraphX failure mode | Overwrites last good `graphx_results.json` with `{"status":"failed","vertices":[]}` (R-017) |

---

## 7. Query-layer data integrity

- `flows` view = curated Parquet, 87 visible columns (2 all-null IP columns hidden dynamically) ✅; `graph_edges` = `edges.csv` with exact 6-column header ✅.
- LIMIT wrapper enforced (cap ≤ 5000); `truncated` flag has a false-positive when rows == cap (minor).
- 15 sample queries: 13 execute with real results; 2 (`top_source_ip`, `protocol_distribution`) return honest `available:false` + real DuckDB binder errors — **no substitute values invented** ✅.
- Missing-column preflight reports actual missing columns ✅.
- ❌ **B-014**: `read_csv_auto('path')` executes → arbitrary local file read (verified).

---

## 8. What is working and trustworthy (preserve)

1. All eight raw CSVs, their byte sizes, row counts, 79-column schema and absence of IP/timestamp/protocol — verified at source.
2. Headline cleaning arithmetic: 2,830,743 → 2,522,255 with 308,381/107/5,734 counters — independently reproduced.
3. Class balance 83.115/16.885, 14 attack categories, day/port/source/byte aggregates — all Parquet-reproducible.
4. Curated Parquet (32 parts, 89 cols) and processed Parquet (39 cols) agree with every dependent JSON.
5. The entire audited ML evaluation layer: leakage controls, split disjointness, matrix/accuracy consistency, AUC provenance, unseen-class handling, prediction fingerprints — reproduced byte-identically.
6. Honest publication of poor unseen-day generalization (68.63%) — must remain prominent.
7. Graph “no fabricated IPs” discipline and its UI disclaimer.
8. DuckDB honest missing-column behavior and real sample-query results.
9. `verify_artifacts.py` as a genuine (if buggy — B-027) consistency checker.

---

## 9. Data-integrity fix priorities

1. **B-018** dedup/provenance determinism + correct `algorithms.md:12` (affects reproducibility of every per-day number)
2. **B-013** exclude or disclose `fwd_iat_total` for regression (model-quality truthfulness)
3. **B-015** apply `LEAKAGE_COLUMNS` to the legacy ML endpoints
4. **B-011** real benign/malicious values in Cassandra inserts (before anyone enables Cassandra)
5. **B-019/B-016/B-017** wrong published numbers (`original_rows`, edge count, risk card)
6. **B-026** label sample vs full provenance in `eda.json`
7. **B-036** regenerate every documented figure from current artifacts; fix the 3 dataset-profile facts; fix “complete source files” wording
8. **R-007** explicit `is_malicious`/`kind` exclusion in `analytics\features.py`
9. **R-006** seeded random sampling (or disclose “head-of-file sample” in UI)
10. **B-014** SQL file-read deny-list (data exfiltration surface)
