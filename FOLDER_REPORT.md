# Detailed Report — `C:\Users\vidis\Desktop\Cyber threat analysis`

*Generated: 2 December 2026*

---

## 1. Top-level summary

The folder contains **one big-data analytics project** ("Cyber Threat Analysis") plus its **raw dataset** and a **distributable ZIP**.

| Entry | Type | Size | Description |
|---|---|---:|---|
| `Cyber-Threat-Analysis\` | Directory | 1.44 GB | The main project: PySpark + Flask + React + Scala GraphX application |
| `MachineLearningCVE\` | Directory | 844 MB | The eight raw CIC-IDS2017 CSV files + an early Streamlit prototype |
| `Cyber-Threat-Analysis.zip` | File | 4.5 MB | Distributable source archive (156 entries, 16.4 MB uncompressed) |

- **Total folder size:** ~2.27 GB (2,439,049,770 bytes)
- **Total files:** 26,101 — of which only **421** are actual project files; the rest are `.venv\` (857 MB) and `frontend\node_modules\` (174 MB) dependencies
- **Project source files:** ~108 (`.py`, `.jsx`, `.scala`, `.ps1`, `.md`, `.sql`, …) ≈ **15,400 lines of code**
- Not a git repository

---

## 2. What the project is

A complete **Big Data Analytics (BDA) college/Showcase project**: it ingests the eight CIC-IDS2017 network-traffic CSVs with **Apache Spark/PySpark**, cleans and curates them into Parquet, runs **Scala Apache GraphX** graph algorithms, trains **scikit-learn** ML models, executes **DuckDB** SQL, optionally persists to **MongoDB/Cassandra** (JSON fallback otherwise), and presents everything in a **ten-page React "SOC" dashboard** with ECharts and Cytoscape.js.

Key honesty constraint documented throughout: the CSVs contain **no IP addresses, timestamps, Flow ID or Protocol columns** — only 79 flow statistics + `Label`. The app therefore builds graphs from real destination ports and deterministic traffic-profile vertices, and **never fabricates IPs**.

### Pipeline run (recorded, `results\pipeline_run.log`)
- Completed **2026-11-25** in **1,776.86 s (~30 min)**
- Read **2,830,743 raw rows** from 8 CSVs → **2,522,255 valid flows** after cleaning
- 308,381 duplicate rows removed, 107 invalid rows removed, 5,734 inf/null values imputed
- GraphX status: `completed`; storage backend: `file-fallback` (no MongoDB configured)

### Headline results (from `results\analysis\overview.json`)
- **2,522,255 flows**, 47.28 GB of traffic, **14 attack categories**
- **2,096,377 benign (83.1%)** vs **425,878 malicious (16.9%)**
- Top attacks: DoS Hulk 172,849 · DDoS 128,016 · PortScan 90,819 · DoS GoldenEye 10,286 · FTP-Patator 5,933 · plus slowloris, Slowhttptest, SSH-Patator, Bot, 3 Web Attacks, Infiltration (36), Heartbleed (11)
- Busiest port: **80** (542k flows, 324k malicious), then 53, 443, 123, 22, 21
- ML (audited run 2026-11-29): random-split binary accuracy **99.79%** / AUC 0.9999; group-split **96.34%**; unseen-day (train Mon–Thu, test Fri) **68.63%** — honest reporting of generalisation drop, with Bot/DDoS/PortScan absent from training

---

## 3. `MachineLearningCVE\` (844 MB) — the raw dataset

Eight CSV files from the **CIC-IDS2017** intrusion-detection benchmark (the `MachineLearningCVE` variant), each 79 columns + `Label`, identical header:

| File | Size | Rows |
|---|---:|---:|
| `Wednesday-workingHours.pcap_ISCX.csv` | 214.7 MB | 692,703 |
| `Monday-WorkingHours.pcap_ISCX.csv` | 168.8 MB | 529,918 |
| `Tuesday-WorkingHours.pcap_ISCX.csv` | 128.8 MB | 445,909 |
| `Thursday-WorkingHours-Afternoon-Infilteration.pcap_ISCX.csv` | 79.3 MB | 288,602 |
| `Friday-WorkingHours-Afternoon-DDos.pcap_ISCX.csv` | 73.5 MB | 225,745 |
| `Friday-WorkingHours-Afternoon-PortScan.pcap_ISCX.csv` | 73.3 MB | 286,467 |
| `Friday-WorkingHours-Morning.pcap_ISCX.csv` | 55.6 MB | 191,033 |
| `Thursday-WorkingHours-Morning-WebAttacks.pcap_ISCX.csv` | 49.6 MB | 170,366 |
| **Total** | **843.7 MB** | **2,830,743** |

Known data-quality issues (documented in `documentation\dataset_profile.md`): duplicate `Fwd Header Length` header (appears twice), literal `inf`/`nan` tokens, ~157k exact duplicate rows, and a bad dash byte in web-attack labels.

**Plus `app.py` (3.7 KB)** — an early **Streamlit prototype** (separate from the main project): upload a CSV, show row/feature counts, a label bar chart, and a NetworkX spring-layout graph connecting attack labels ↔ top 12 destination ports. Requires `streamlit`, `networkx`, `matplotlib` (not in the main `requirements.txt`).

---

## 4. `Cyber-Threat-Analysis\` — the main project (1.44 GB)

### 4.1 Code & configuration (first-party source)

| Path | Contents |
|---|---|
| `README.md` (18.6 KB) | Exhaustive 10-section readme: structure, tech roles, prerequisites, install, run options, data flow, dashboard pages, deliverables, interpretation notes |
| `run.py`, `run_pipeline.py` | Entry points: Flask server / Spark pipeline CLI |
| `setup.ps1`, `start.ps1`, `stop.ps1` | One-command Windows setup; start/stop Flask (5000) + Vite (5173) in separate windows |
| `requirements.txt` | flask, pyspark 3.5.6, pymongo, cassandra-driver, pandas, numpy, reportlab, pytest, scikit-learn, scipy, duckdb, pyarrow |
| `.env.example`, `.gitignore`, `pytest.ini` | Config (DATA_DIR, Spark memory, GraphX, sample sizes, Mongo/Cassandra toggles) |

**`bigdata\` (9 modules, ~70 KB)** — PySpark layer:
`ingest.py` (discover/read 8 CSVs), `preprocess.py` (canonicalise columns, fix duplicate header, inf/NaN → null → impute, dedupe, validate), `analytics.py` (KPIs, attack/threat triage), `graph_export.py` (directed edge export), `benchmark.py` (CSV vs Parquet, cold vs cached), `pipeline.py` (orchestration), `config.py`, `utils.py`.

**`analytics\`** — bounded EDA (`eda.py`), feature selection & Parquet feature export (`features.py`, `preprocessing.py` → 39 columns / 36 selected features).

**`machine_learning\` (6 modules, ~190 KB)** — `classification.py` (RF/DT/LogReg, binary + multiclass), `regression.py` (Linear/DT/RF on `flow_duration`), `anomaly_detection.py` (Isolation Forest), `evaluation.py` (60 KB — the largest module: ROC, confusion matrices, three split strategies, metric consistency checks), `common.py`.

**`backend\`** — Flask app: `routes\api.py` (REST API) + `services\` (analysis, advanced, data upload/validation, job orchestration, **report_service.py** 28 KB — CSV/JSON export + 14-section PDF generation).

**`database\`** — `mongo_client.py` (PyMongo with honest JSON fallback → `storage\store.json`, 4.4 MB), `cassandra_client.py` (optional CQL), `operations_service.py` (29 KB — **42 real engine operations** across MongoDB/Cassandra/Spark/GraphX).

**`queries\`** — `query_engine.py` (14.6 KB DuckDB read-only SQL over Parquet, history, timing, CSV export) + `sample_queries.sql` (15 sample queries).

**`graphx\`** — Scala/sbt sub-project: `src\main\scala\cyber\ThreatGraphX.scala` (17.4 KB — degree, PageRank, connected components, triangle count), `build.sbt`, bundled `tools\sbt-launch.jar` (3.8 MB), smoke graph `tools\smoke_edges.csv`, compiled `target\` output.

**`tests\`** — 3 pytest suites (`test_core.py`, `test_api.py`, `test_ml_evaluation.py`, ~19 KB) — **34 tests, all passing** per `documentation\testing.md`.

**`tools\`** — `verify_artifacts.py` (21 KB artifact-contract checker, prints "VERIFICATION PASSED"), `smoke_one_file.py`, `generate_advanced_artifacts.py`.

**`hadoop\bin\`** — bundled `winutils.exe` (112 KB) + `hadoop.dll` (85 KB), Hadoop 3.3.5 Windows helpers so Spark can write Parquet.

### 4.2 `frontend\` (176 MB — 174 MB of it `node_modules`)

React 18 + Vite 6 + Tailwind 3 + Radix/shadcn-style UI + **ECharts** + **Cytoscape.js** + lucide-react.

- **10 pages:** Overview, Datasets, Attacks, NetworkGraphPage, ThreatIntelligence, BigDataAnalytics, **MachineLearning.jsx (54 KB — largest page)**, QueryExplorer, DataAnalysisLab, Reports
- **Key components:** `NetworkGraph.jsx` (23.5 KB Cytoscape graph), `AppLayout.jsx` (12.4 KB sidebar + Presentation Mode), `ui\` primitives (button, card, table, tabs, dialog, select, tooltip, …), `charts\EChart.jsx`, `lib\api.js` (9.2 KB API client), `lib\chartTheme.js` (graphite/sage theme)
- `dist\` — production build present (2 MB JS + 35 KB CSS)
- No `.env` secrets; `frontend\.env.example` only sets an API base URL

### 4.3 `data\` (498 MB — generated)

- `curated\` — **32 Snappy Parquet part files** (~9.2 MB each, ~296 MB) = cleaned 2.52M-flow dataset + `.crc` checksums
- `processed\` — `cic_ids2017_features.parquet` (191 MB, 39 feature columns) + `cic_ids2017_sample.csv` (243 KB preview)
- `uploads\` — empty (for CSV uploads)

### 4.4 `results\` (7.8 MB — all computed artifacts)

- **Analysis JSON:** `overview.json`, `attacks.json`, `threats.json`, `eda.json` (51 KB), `preprocessing.json`, `anomalies.json`, `regression.json` (158 KB), `classification.json` (1.18 MB), `ml_evaluations.json` (1.45 MB), `bigdata_operations.json`, `bigdata.json`, `query_history.json`
- **Machine Learning:** `evaluation_summary.json` (337 KB), per-strategy results under `random_split\`, `group_split\`, `unseen_day\` (classification + regression each), `model_comparison\`, `original_baseline.json`
- **Graph:** `edges.csv` (215 KB), `vertex_map.tsv` (57 KB), `graph_payload.json` (2 MB — Cytoscape), `graphx_results.json` (474 KB), `graphx_run.log`
- **Reports:** 5 PDFs — 4 timestamped runs (2026-11-28 → 11-29) + `cyber_threat_report_final.pdf` (20 KB, 8 pages, 14 sections)
- **Logs:** `pipeline_run.log`, `backend.log`, `backend_final.log` (595 KB), `frontend_final.log`, `dev_servers.json`

### 4.5 `documentation\` (91 KB — 10 documents)

`architecture.md` (7 KB), `algorithms.md` (10.6 KB), `api.md` (22.4 KB — endpoint reference), `testing.md` (17 KB — full verification log with pass/fail table), `ml_audit.md` (14.7 KB — metric correctness audit), `features.md` (6 KB — candid implemented-vs-proposed breakdown), `dataset_profile.md`, `CONTRACTS.md` (10.5 KB), `features`/`dataset` notes, `images\` (empty).

### 4.6 Dependency / build noise (safe to delete if space needed)

| Directory | Size | Note |
|---|---:|---|
| `.venv\` | 857 MB | Python 3.13 venv: pyspark, scikit-learn, pandas, duckdb, pyarrow, pyspark, etc. |
| `frontend\node_modules\` | 174 MB | npm dependencies |
| `graphx\target\` + `project\target\` | 1.2 MB | sbt build output |
| `__pycache__\` folders (~30) | ~0.5 MB | Compiled bytecode |
| `.pytest_cache\` | 3.4 KB | Test cache |

---

## 5. `Cyber-Threat-Analysis.zip` (4.5 MB)

Built **2026-11-29**; **156 entries / 16.8 MB uncompressed**. Verified contents: all source, tests, docs, computed JSON artifacts, GraphX results, final PDF, bundled sbt launcher, Hadoop helpers, `store.json`.

Deliberately **excludes**: the 8 raw CSVs (844 MB), `.venv`, `node_modules`, `dist`, Parquet files, `__pycache__`, local `.env`, `dev_servers.json`, GraphX `target\`, `.pytest_cache`.

---

## 6. Notable observations

1. **Two different codebases** live side by side: the early Streamlit prototype in `MachineLearningCVE\app.py` and the full Flask/React/Spark project in `Cyber-Threat-Analysis\`.
2. **Hardcoded foreign paths**: `README.md` and `.env.example` point to `C:\Users\bibha\OneDrive\Desktop\Cyber threat analysis\MachineLearningCVE` — on this machine (`C:\Users\vidis\Desktop\...`) `DATA_DIR` must be edited before the pipeline will find the CSVs.
3. **Nothing is a git repo** — no version history anywhere.
4. **MongoDB/Cassandra were never actually run** — everything uses the JSON file fallback (`database\storage\store.json`) and honestly reports `not_configured` / `file-fallback`.
5. **Evidence of real work**: full pipeline log, 34 passing tests, artifact verification pass, 5 PDF report generations, an audited ML recompute (417 s), and browser smoke tests all recorded in `documentation\testing.md`.
6. **~1 GB of the 2.27 GB is regenerable** (`.venv`, `node_modules`, Parquet) — the actual unique content is roughly: dataset (844 MB) + source/results/docs (~10 MB) + ZIP (4.5 MB).

---

## 7. How to run it (as documented)

```powershell
cd "C:\Users\vidis\Desktop\Cyber threat analysis\Cyber-Threat-Analysis"
# edit .env -> DATA_DIR=C:/Users/vidis/Desktop/Cyber threat analysis/MachineLearningCVE
.\setup.ps1          # venv + pip + npm + CSV discovery
.\start.ps1          # Flask :5000 + Vite :5173
# open http://localhost:5173 and click "Run Analysis"
```
Or run the Spark pipeline directly: `.\.venv\Scripts\python.exe run_pipeline.py`
