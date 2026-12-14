# IMPLEMENTATION_ROADMAP.md — Correction Plan (awaiting approval)

**Status:** PROPOSAL — no application source has been modified. All work below waits for explicit approval.
**Principle:** fix truthfulness and breakage first, then UX polish. Preserve every working feature, real computation, and honest disclosure (especially the 68.63% unseen-day generalization).

---

## Phase 0 — Unblock the environment (prerequisite for everything)

| # | Task | Fixes | Risk |
|---|---|---|---|
| 0.1 | Recreate `.venv` with the local interpreter (`python -m venv .venv --clear`) and reinstall `requirements.txt` (keep pinned versions; do **not** upgrade ranges). Leave the old `.venv` contents untouched until the new one imports successfully. | B-003 | Low — no source change |
| 0.2 | Create local `.env` from `.env.example` with `DATA_DIR=C:/Users/vidis/Desktop/Cyber threat analysis/MachineLearningCVE` (default path in `config.py` already resolves correctly; the example file is the only broken link). | B-003 | Low |
| 0.3 | Fix `setup.ps1` to validate the venv interpreter *executes* (not just exists) and to write `DATA_DIR` as a relative-resolved path. | B-003 | Low |
| 0.4 | Run `pytest -q` → establish a green baseline (34 tests; clear the stale `lastfailed` entry by a real run). Record Java version present on this machine; if Java is missing, mark Spark/GraphX stages as environment-blocked (honestly), don't fake them. | R-030, R-016 | Low |
| 0.5 | Verify `/api/health` + `/api/overview` against current artifacts with the repaired env. | — | Read-only |

**Gate:** `pytest` green + `GET /api/health` returns 200 before any code fix lands.

---

## Phase 1 — Critical correctness & truthfulness (S1/S2 backend + data)

Order chosen by dependency (each item's verification assumes previous items pass).

| Step | Task | Bug IDs | Files touched | Verification |
|---|---|---|---|---|
| 1.1 | Fix pipeline progress calls: `_progress(progress_callback, …)` at `:206`; wrap `generate_all` callback as 3-arg lambda; **remove the blanket except** so programming errors fail the job loudly; add `run_ml_evaluations` to `generate_all` (without changing metric logic). | B-001, B-002 | `bigdata\pipeline.py`, `backend\services\advanced_service.py`, `tools\generate_advanced_artifacts.py` | Full pipeline run completes `ok:true` with `advanced.status=completed`; deleted artifact regenerates; `verify_artifacts.py` passes |
| 1.2 | SQL guard: deny `read_csv_auto(`, `read_text(`, `read_blob(`, `parquet_scan(`, `glob(`, `read_csv(` in `query_engine._validate`; restrict `PRAGMA` to a safe list; default `API_HOST=127.0.0.1` in `.env.example`/`config.py`. | B-014, R-001, R-003 | `queries\query_engine.py`, `bigdata\config.py`, `.env.example` | File-read query → 422 contract error; all 15 samples still pass; traversal/DML tests unchanged |
| 1.3 | Status honesty: `mongo_client.health().connected = self._client is not None` (+ separate `fallback_available`); Cassandra inserts use real per-day benign/malicious from `attacks.by_day`; `operations_service` default missing GraphX status → `unknown`, never `completed` on failure; fix “MONGO_URI not configured” message for connect failures; compute `ready` from real probes. | B-011, B-012, B-028 | `database\mongo_client.py`, `database\cassandra_client.py`, `backend\services\operations_service.py` | Dead `MONGO_URI` → `connected:false` + correct message; unit test asserts Cassandra insert values equal `overview.json day_distribution` |
| 1.4 | Job service: return `dict(job)` from `job()`; move `_persist` outside the lock (debounced); reconcile persisted `running` jobs to `interrupted` on startup; check store for active job before starting a second. | B-020 | `backend\services\job_service.py` | Concurrent status polling during run → no 500; restart mid-run → `interrupted`; test for dict-copy race |
| 1.5 | Spark session ownership: operations must not `spark.stop()` a session they didn't exclusively create; ensure failed acquisition still cleans up. | B-021 | `backend\services\operations_service.py`, `bigdata\utils.py` | Pipeline + concurrent spark op both survive; no orphan `java.exe` after failure |
| 1.6 | HTTP contract: catch `FileNotFoundError` in reports export (→409), add `TypeError` to `_advanced_failure` (→400), JSON handlers for 413/405/400, upload size-check **before** write + rollback on multi-file failure + `MAX_CONTENT_LENGTH` sane bound; PDF filenames use `time_ns`/uuid + atomic temp-rename. | B-022, B-023, B-024 | `backend\routes\api.py`, `backend\app.py`, `backend\services\data_service.py`, `backend\services\report_service.py` | Fresh-extract export → 409 JSON; bad `limit` → 400; oversize upload → JSON 413 + zero residue; parallel PDF posts → two valid files |
| 1.7 | Regression target proxy: add `fwd_iat_total` (and any \|r\|>0.98 feature) to target-specific exclusions in both `regression.DERIVED_FEATURES` and `evaluation.py`; **re-run the audited evaluation** and publish the new (lower, honest) R² with the exclusion list; add a disclosure line in `ml_audit.md` + ML page. | B-013 | `machine_learning\regression.py`, `machine_learning\evaluation.py`, `documentation\ml_audit.md`, frontend ML page note | New artifact excludes the feature; consistency checks pass; R² drop is shown, not hidden |
| 1.8 | Legacy ML leakage: apply `evaluation.LEAKAGE_COLUMNS` (+`kind`) inside `common.available_features()` and `features.select_features(exclude=…)`. | B-015, R-007 | `machine_learning\common.py`, `analytics\features.py` | Unit test: selector never returns `is_malicious`/`kind`/`day`/`source_file` even with `preprocessing.json` absent |
| 1.9 | Artifact-number corrections: distinct-edge count in `graph_export.py:136`; highest-risk selection by `risk_score`; stop overwriting `rows_estimate` (keep `rows_raw`/`rows_clean`); exclude `BENIGN` from `threats.attack_labels`; add `day`+`source_file` (and IPs when present) to the dedup key **or** correct `algorithms.md` + docstring to match global dedup (decision needed — see Open Questions). | B-016, B-017, B-018, B-019, R-008, R-021 | `bigdata\graph_export.py`, `bigdata\analytics.py`, `bigdata\pipeline.py`, `bigdata\preprocess.py`, docs | Recomputed values match independent Parquet queries; pipeline run twice → identical `day_distribution` |
| 1.10 | Frontend S1/S2 (can run parallel to 1.4–1.9): health tooltip string guard; PDF download via existing `/api/reports/file`; Data Lab `0.00%` → `—`/empty states; per-tab error gating; `graph.error` inline handling; `useApiData` `refreshing` vs `loading` (no unmount on refetch); ML buttons wired to `POST /classification/run` + `/regression/run` (or selects removed with honest label); `<Link>` instead of `<a href>`; NotFound route. | B-004, B-005, B-006, B-007, B-008, B-009, B-010, B-033 | `frontend\src\*` | Checklist in Phase 3 verification; `npm run build` clean; hover badge no crash; PDF downloads byte-identical |

**Gate after Phase 1:** full pipeline run green · `pytest -q` green (with new tests below) · `verify_artifacts.py` passes · no HTML error responses · no fabricated zeros/connected-false-positives anywhere.

### New tests to add in Phase 1 (currently missing)
- `test_pipeline.py`: progress callback signature regression (would have caught B-001), dedup determinism (two-pass equality), `rows_raw` preservation.
- `test_query_security.py`: file-read functions rejected, DML rejected, LIMIT enforced, `truncated` semantics.
- `test_job_service.py`: dict-copy race, interrupted-reconciliation, single-active-job guard.
- `test_upload.py`: oversize → JSON 413 + no residue, partial multi-file rollback.
- `test_leakage.py`: `is_malicious`/`kind` exclusion on the legacy path; regression target-proxy exclusion.
- `test_cassandra_values.py`: insert payload equals computed day distribution (pure function test, no cluster needed).

---

## Phase 2 — Data/documentation integrity

| Step | Task | Bug IDs | Verification |
|---|---|---|---|
| 2.1 | Regenerate **every** numeric example in `testing.md`, `api.md`, `README.md`, `CONTRACTS.md`, `frontend\README.md` from current artifacts (R², RMSE, accuracy, `edge_limit`, `algorithms` key, feature counts). | B-036 | Doc-vs-artifact spot-check script (extend `verify_artifacts.py` to grep doc figures) |
| 2.2 | Fix `dataset_profile.md`: header position 36→35; remove “occasional blanks”; state 0 blanks / 5,734 inf-nan tokens. | B-036 | Header scan re-run confirms |
| 2.3 | Fix “complete source files” wording → “complete weekday/Friday files **as sampled (first 60,000 curated rows)**” in `evaluation.py:58,485`, `ml_audit.md:163-164`, UI notes. | B-036 | Text matches `ML_SAMPLE_ROWS` config |
| 2.4 | `eda.json` provenance: namespace sample-derived blocks with `source`+`n`; flag degraded fallbacks (`R-019`); note that 5,734 imputed == 5,734 infinite (same cells). | B-026, R-019, R-020 | Every count block carries scope metadata |
| 2.5 | `bigdata.json curated_partitions` reconcile (16 vs 32) — recompute from actual files at write time. | — | Value == `part-*` count |
| 2.6 | Sampling: switch `features.read_sample` to seeded `orderBy(rand(42))` (config flag to keep head-sample if perf demands) **or** label results “head-of-file sample” in UI/methodology. | R-006 | Deterministic across runs; disclosure present |
| 2.7 | Fix `benchmark.py` to time both sides with `count()`; correct the speedup label. | R-005 | Numbers recomputed, label honest |
| 2.8 | `.gitignore`: stop ignoring small result JSONs needed for a usable clone (or add `results/seed/`), ignore `dev_servers.json`, document the binary exclusions; keep `graphx/tools/*.jar` situation documented (ZIP ships it, git doesn't). | B-032 | `git status` sanity after simulated fresh clone |
| 2.9 | `verify_artifacts.py` repairs: per-strategy validation inside the loop, safe casts, `source` init; extend it to assert doc figures + dedup determinism + leakage columns on legacy path. | B-027 | Verifier passes on good artifacts, **fails loudly** on a deliberately corrupted one |
| 2.10 | Docs for GraphX triangle-count: document bipartite structure ⇒ 0 triangles is expected; add synthetic-graph test with known triangle count (Scala smoke extension). | R-018 | Synthetic graph yields non-zero triangles |

---

## Phase 3 — Frontend design system (premium dark SOC)

> No page redesigns from scratch — converge the existing ten pages onto one system. All real data flows stay identical.

| Step | Task | Notes |
|---|---|---|
| 3.1 | **Typography:** self-host Inter (woff2 in `frontend/public/fonts`, `@font-face` in `index.css`) + keep system mono; define the 5-step type scale as utilities; eliminate `text-[9px]`/`text-[10px]` ad-hoc sizes; fix h1→h3 jumps. | Fixes C-001, C-003 |
| 3.2 | **Color:** audit every hardcoded hex/`slate-*` against tokens (known: `DataAnalysisLab:63`, `MachineLearning:74`, `ui/table:16`); give StatCard 6 genuinely distinct tone colors (contrast-checked on `card`); fix NetworkGraph legend to derive from the same style array as Cytoscape (single source of truth). | Fixes C-002, C-004, C-005 |
| 3.3 | **Spacing rhythm:** standardize page `space-y-6` / section `space-y-4` / grid `gap-4` / card `p-5`; extract shared `TableHeader` cell. | Fixes drift noted in FRONTEND_AUDIT §4 |
| 3.4 | **State layer:** upgrade `useApiData` → `useResource` (`loading`/`refreshing`/`error`/`data` kept during refresh); introduce `<Section>` wrapper (skeleton → inline error+retry → empty → children); apply to every table/chart/section across all 10 pages. | Fixes B-007/008/009/010 class issues + missing states matrix |
| 3.5 | **Charts:** `<Chart>` wrapper (loading/empty/error, fixed heights, consistent theme entry); per-chart error instead of silent empty. | — |
| 3.6 | **Routing/perf:** `React.lazy` + `Suspense` per route (kills the 2 MB first paint, R-029); NotFound page; `Link` everywhere; header Play button wired to the run-pipeline dialog or removed. | Fixes B-033, R-029, C-006 |
| 3.7 | **Controls honesty:** ML selects → real `POST …/run` calls (preferred, endpoints exist and validate) or removal with honest button copy; Reports PDF Download button via `/api/reports/file`; chart-capture checklist showing captured vs expected (raise or chunk `MAX_CAPTURES`); BigData engine `ready` fed from real status endpoint (after 1.3). | Fixes B-005, B-006, B-034 |
| 3.8 | **Micro-polish:** per-attack categorical palette (14 distinguishable colors), graph loading progress for the 2 MB payload, SQL error detail collapsed-but-available, empty states for Attacks/ML/DataLab tables, PDF generation progress. | Attacks/ML/DataLab gaps in FRONTEND_AUDIT §5 |
| 3.9 | **Guardrails:** ESLint (`react-hooks`, `react-refresh`) + Playwright smoke over all 10 routes + a `console.error` assertion; CI-friendly `npm run lint && npm run build`. | Fixes R-028 |
| 3.10 | Bundle: verify chunking after lazy routes; consider importing echarts modules on demand. | R-029 |

**Phase 3 verification:** all 10 routes render without console errors (existing testing.md browser-smoke procedure re-run) · design-token audit script (no raw hex outside `tailwind.config.js`/`chartTheme.js`) · every table has 4 states · no `0.00%`-style fallbacks · PDF contains the expected chart list or an explicit gap list · honest ML degradation figures still prominently displayed.

---

## Phase 4 — Hardening & coverage (optional, after approval of 1–3)

1. Auth/token middleware for mutating endpoints + localhost default bind (R-001) — or explicit “demo, no auth” banner.
2. CORS fail-closed (R-002); traceback sanitization (R-004).
3. Unit tests for `preprocess`/`analytics`/`graph_export`/`operations_service`/`report_service` (coverage gaps in BACKEND_AUDIT §9).
4. Async ML evaluation job (currently a blocking 417 s HTTP call, endpoint #21) — convert to job-service pattern already built.
5. Frontend SWR-style shared cache to cut Data Lab's 7 requests.
6. Spark session pool/ownership refactor (full fix for B-021 beyond the guard).
7. Cassandra end-to-end verification **only if** a local cluster is provided (never claim otherwise).

---

## Recommended correction order (summary)

```
Phase 0   env repair (venv, .env, pytest baseline)          ← blocks everything
Phase 1   1.1 pipeline crash → 1.2 SQL security → 1.3 status honesty
          → 1.4/1.5 job+spark races → 1.6 HTTP contract
          → 1.7/1.8 ML leakage/target-proxy → 1.9 artifact numbers
          → 1.10 frontend S1/S2 (parallelizable)
Phase 2   docs regenerated from artifacts, provenance labels, sampling, verifier
Phase 3   design system: tokens → states → routing/perf → controls honesty → polish
Phase 4   hardening & coverage
```

---

## Open questions for approval

1. **Dedup semantics (B-018):** prefer (a) include `day`+`source_file` in the dedup key → per-day stats become fully reproducible but `duplicates_removed` will drop (cross-day dups retained), or (b) keep global dedup and correct the documentation to say per-day attribution is arbitrary? *(Recommendation: (a) — matches the documented intent and makes every day-level number reproducible.)*
2. **Regression target proxy (B-013):** (a) exclude `fwd_iat_total` and publish the lower honest R², or (b) keep it but add prominent disclosure? *(Recommendation: (a) + disclosure of the r=0.9996 relationship.)*
3. **ML run buttons (B-006):** wire to existing per-model endpoints, or remove the model/target selects? *(Recommendation: wire them — the endpoints already exist and validate input.)*
4. **Auth (R-001):** add a simple token, or bind localhost + add a visible “unauthenticated demo” banner? *(Recommendation for a college demo: localhost + banner.)*
5. **`.gitignore` (B-032):** track small result JSONs so a fresh clone has a working dashboard, or accept the 30-minute pipeline prerequisite and document it loudly?

**Awaiting your approval on the phases above before any source file is modified.**
