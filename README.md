# Cyber Threat Network Analysis Using Big Data and Graph Analytics

A complete Big Data Analytics (BDA) project that processes the eight attached CIC-IDS2017 CSV files with **Apache Spark / PySpark**, stores computed results in **MongoDB (or a JSON fallback)**, runs genuine **Apache Spark GraphX (Scala)** analytics, and presents the findings in a dark SOC-style **ten-page React dashboard** with **Apache ECharts** and **Cytoscape.js**.

The dashboard also includes real **scikit-learn** classification/regression/anomaly models, **DuckDB** analytical SQL, exploratory data analysis, and a preprocessing stage that saves a separate feature-ready Parquet dataset.

> **Scope note:** the attached CSVs are the `MachineLearningCVE` variant. They contain 79 flow-statistics columns and a `Label`, but **no `Source IP`, `Destination IP`, `Timestamp`, `Flow ID`, or `Protocol` columns**. The application therefore builds a truthful graph from **observed destination ports** and **deterministic traffic-profile vertices derived from real flow fields**. SQL queries that need IP/protocol columns report the missing column instead of inventing values. No IP address is ever fabricated.

---

## 1. Project structure

```text
Cyber-Threat-Analysis/
├── frontend/                 React + Vite + Tailwind + shadcn-style UI + ECharts + Cytoscape
├── backend/                  Flask REST API, job orchestration, exports, PDF reports
│   ├── routes/
│   └── services/
├── bigdata/                  PySpark ingestion, cleaning, aggregation, graph export, benchmarking
├── analytics/                Bounded EDA and preprocessing over curated Parquet
├── machine_learning/         Classification, regression and Isolation Forest on real samples
├── queries/                  DuckDB SQL engine, 15 sample queries, CSV export, history
├── graphx/                   Scala / sbt Apache GraphX application (degree, PageRank, CC, triangles)
├── database/                 PyMongo client, optional Cassandra CQL client, operation runner, file fallback
├── data/                     curated Parquet, uploads and generated processed dataset
├── results/                  analysis JSON, graph JSON/CSV, PDF reports, run log
├── documentation/            architecture, algorithms, API, testing, dataset and feature notes
├── tests/                    pytest unit/API tests
├── tools/                    artifact verification, one-file smoke test, advanced generator
├── setup.ps1                 One-command Windows environment setup
├── start.ps1 / stop.ps1      Start/stop Flask + Vite in separate windows
├── requirements.txt
├── .env.example
└── README.md
```

Full architecture diagram: [`documentation/architecture.md`](documentation/architecture.md).

---

## 2. Technology roles (what is actually implemented)

| Technology | Concrete role in this project |
|---|---|
| PySpark / Spark DataFrames | Reads all eight CSVs in one distributed scan, canonicalises 79 columns, handles duplicate `Fwd Header Length`, converts `inf`/`NaN`, deduplicates, validates, writes curated Parquet, computes every KPI/aggregation and exports graph edges. |
| Spark SQL | All `groupBy`, `countDistinct`, `approx_count_distinct`, `collect_set` and aggregations behind the dashboard. |
| Scala GraphX | Separate sbt application computes directed degrees, PageRank, connected components and canonical triangle count from the exported edges. No Python library is substituted for these metrics. |
| scikit-learn | Random Forest / Decision Tree / Logistic Regression classifiers, Random Forest / Decision Tree / Linear Regression regressors, Isolation Forest anomaly ranking, and Random Forest feature importance for selection. |
| DuckDB + PyArrow | Read-only analytical SQL directly over curated Parquet, with bounded result sets and real error messages for missing columns. |
| MongoDB | Real PyMongo `find()`/aggregation operations for dataset metadata, analysis, graph results, threat triage and job state when `MONGO_URI` is set. Otherwise an atomically written JSON store is used and named as `file-fallback`. |
| Apache Cassandra | Optional CQL keyspace with dataset, attack, daily-traffic, port and run-summary tables. When disabled the UI reports `not_configured`; no Cassandra result is simulated. |
| Flask | REST API, background job control, CSV upload, dataset preview, exports and PDF generation. |
| React + Tailwind + shadcn-style components | Ten-page responsive graphite/sage SOC dashboard with Presentation Mode: Overview, Datasets, Attacks, Network Graph, Threat Intelligence, Big Data Analytics, Machine Learning, Query Explorer, Data Analysis Lab, Reports. |
| Apache ECharts | Attack, day, port, volume, correlation, ROC, confusion-matrix, residual and performance charts. |
| Cytoscape.js | Interactive port/profile graph with filtering, layouts and GraphX node details. |

---

## 3. Prerequisites

| Tool | Version used here | Notes |
|---|---|---|
| Python | 3.13.3 | Python 3.10+ should work; PySpark 3.5.6 was installed. |
| Java | Temurin 8 (1.8.0_504) | Spark 3.5 supports Java 8/11/17. |
| Node.js | 26.13.1 | Frontend build tested with this version. |
| sbt | 1.9.7 launcher bundled in `graphx/tools/sbt-launch.jar` | Only needed for the Scala GraphX job. |
| Hadoop Windows helpers | `hadoop/bin/winutils.exe` + `hadoop.dll` (Hadoop 3.3.5) | Bundled so Spark can write Parquet on Windows without a system Hadoop install. |
| MongoDB | Optional | Without `MONGO_URI`, the file fallback is used automatically. |
| Apache Cassandra | Optional | Without `CASSANDRA_ENABLED=true`, no CQL is executed and the UI reports `not_configured`. |

The eight CSVs are expected in the sibling `MachineLearningCVE` folder (`DATA_DIR` default resolves to `<project parent>\MachineLearningCVE`). `DATA_DIR` in `.env` is a configurable absolute or project-relative path; `DATASET_DIR` remains as a compatibility alias. The script never writes to that folder.

---

## 4. Installation and configuration

### 4.1 One-command setup (recommended on Windows)

```powershell
cd "C:\Users\vidis\Desktop\Cyber threat analysis\Cyber-Threat-Analysis"
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\setup.ps1
```

`setup.ps1` creates `.venv`, installs `requirements.txt`, copies `.env.example` to `.env` (only if missing), runs `npm install`, and verifies that all eight CSVs are discovered. It prints the exact commands for the next steps.

### 4.2 Manual setup

```powershell
cd "C:\Users\vidis\Desktop\Cyber threat analysis\Cyber-Threat-Analysis"
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
Copy-Item .env.example .env
cd frontend
npm.cmd install
cd ..
```

PowerShell may block `npm.ps1`; use `npm.cmd`. Edit `.env` if the dataset folder moves. **Never put real MongoDB credentials in a committed file** — use a local `.env` or environment variables.

### 4.3 GraphX / sbt

`sbt` is optional because a launcher is bundled:

```powershell
cd graphx
java -jar tools\sbt-launch.jar "runMain cyber.ThreatGraphX ../results/graph/edges.csv ../results/graph/graphx_results.json --master local[*]"
cd ..
```

On a machine with `sbt` installed, the pipeline finds it automatically. Alternatively set `GRAPHX_SBT_LAUNCHER` in `.env`.

### 4.4 MongoDB (optional)

```powershell
# In .env
MONGO_URI=mongodb://localhost:27017
MONGO_DB=cyber_threat_analysis
```

`GET /api/health` reports the active backend. If MongoDB is unreachable, the app logs the error and continues with the JSON fallback so analysis is never blocked by infrastructure.

### 4.5 Cassandra (optional)

```powershell
# In .env
CASSANDRA_ENABLED=true
CASSANDRA_CONTACT_POINTS=127.0.0.1
CASSANDRA_PORT=9042
CASSANDRA_KEYSPACE=cyber_threat_analytics
CASSANDRA_LOCAL_DATACENTER=datacenter1
# CASSANDRA_USERNAME=cassandra
# CASSANDRA_PASSWORD=cassandra
```

Start Cassandra, then refresh **Big Data Analytics → Apache Cassandra** and run the operation
catalogue. The application creates the keyspace/tables and inserts aggregates that were already
computed by Spark. `GET /api/bigdata/operations/status` reports `not_configured`,
`driver_missing`, `error` or `connected` exactly as observed. If the driver is missing, install
`requirements.txt` (which includes `cassandra-driver==3.30.1`).

---

## 5. Running the project

### Option A — start both servers (recommended)

```powershell
.\start.ps1
```

This opens two windows: Flask at `http://localhost:5000` and Vite at `http://localhost:5173`. Open `http://localhost:5173`, then click **Run Analysis** on the Overview page. Progress is streamed from `POST /api/analyze` (alias of `/api/pipeline/run`) and `GET /api/pipeline/status/<job_id>`. Use `.\stop.ps1` to stop both.

Manual equivalent in two terminals:

```powershell
# Terminal 1
.\.venv\Scripts\python.exe run.py

# Terminal 2
cd frontend
npm.cmd run dev
```

### Option B — run the Spark pipeline directly

```powershell
.\.venv\Scripts\python.exe run_pipeline.py *> results\pipeline_run.log
```

This prints stage-by-stage progress and a final JSON summary. The pipeline also regenerates EDA, preprocessing, ML and anomaly artifacts from the curated Parquet before it finishes.

### Option C — refresh only the advanced artifacts

After a completed pipeline, if you only need to refresh the ML/EDA/SQL layers:

```powershell
.\.venv\Scripts\python.exe tools\generate_advanced_artifacts.py
```

### Option D — test the API without the UI

```powershell
.\.venv\Scripts\python.exe run.py
curl http://localhost:5000/api/health
```

---

## 6. Data flow

1. **Ingest** — `bigdata/ingest.py` discovers all eight CSVs from `DATA_DIR`, reads them as strings with `spark.read.csv`, and attaches `source_file` and `day` from each filename.
2. **Preprocess** — `bigdata/preprocess.py` canonicalises column names. Spark's CSV reader disambiguates the duplicate raw `Fwd Header Length` headers as `Fwd Header Length34` and `Fwd Header Length55`; both are retained. It nulls `inf`/`nan` tokens, casts to double, imputes nulls with zero, drops exact duplicates, validates rows, and derives source/destination endpoints.
3. **Curate** — cleaned data is written once to columnar Parquet under `data/curated/`; all later aggregations read that cache. Original CSVs are never modified.
4. **Analyse** — `bigdata/analytics.py` computes overview, attack and threat-triage JSON. `bigdata/benchmark.py` measures CSV vs Parquet and cold vs cached aggregation.
5. **Graph export** — `bigdata/graph_export.py` aggregates flows into at most `GRAPH_MAX_EDGES` directed edges and writes `results/graph/edges.csv` plus the Cytoscape payload.
6. **GraphX** — `graphx/src/main/scala/cyber/ThreatGraphX.scala` runs real GraphX algorithms and writes `graphx_results.json`; metrics are merged into Cytoscape nodes.
7. **Advanced analysis** — `analytics/` computes EDA statistics and writes `data/processed/cic_ids2017_features.parquet` with 39 selected features; `machine_learning/` trains and evaluates classifiers/regressors and ranks anomalies after a train/test split with training-only median imputation; `queries/` executes read-only DuckDB SQL. Every value comes from real rows.
8. **Persist + serve** — `database/mongo_client.py` upserts every artifact, optional Cassandra CQL tables store computed aggregates, `database/operations_service.py` runs the engine catalogues, and Flask exposes everything through the REST API for React.

---

## 7. Dashboard pages

| Route | Page | Primary endpoint(s) |
|---|---|---|
| `/overview` | Overview KPIs and distributions | `/api/overview`, `/api/analyze` |
| `/datasets` | Dataset discovery, preview, upload | `/api/datasets`, `/api/datasets/preview` |
| `/attacks` | Attack taxonomy and comparisons | `/api/attacks` |
| `/network` | Cytoscape graph + GraphX metrics | `/api/graph` |
| `/threats` | Risk-ranked investigations | `/api/threats` |
| `/bigdata` | MongoDB/Cassandra/Spark/GraphX operations, stage timings, benchmarks, GraphX status | `/api/bigdata`, `/api/bigdata/operations`, `/api/bigdata/operations/status`, `/api/bigdata/operations/run` |
| `/machine-learning` | Binary/multiclass classification, regression, strategy comparison, per-attack analysis | `/api/ml/evaluations`, `/api/ml/config`, `/api/classification`, `/api/regression` |
| `/queries` | DuckDB SQL editor, samples, history, timing, CSV export | `/api/queries`, `/api/queries/export` |
| `/data-lab` | EDA, preprocessing, ML summary, big-data and graph views | `/api/eda`, `/api/preprocessing`, `/api/anomalies` |
| `/reports` | CSV/JSON exports and PDF generation | `/api/reports`, `/api/reports/export`, `/api/reports/pdf` |

### Presentation Mode

Click **Present** in the application header (or press `Esc` to exit). The graphite/sage theme
minimises the sidebar, adds a compact sticky navigation strip, expands the content width,
enlarges chart and table typography, hides explanatory prose, and requests browser fullscreen
where permitted. The choice persists in `localStorage` as `cyber-threat-presentation-mode`.
Navigation and the exit control remain visible so every one of the ten routes can be demoed.

---

## 8. Deliverables index

| Deliverable | Location |
|---|---|
| Frontend source (10 pages) | `frontend/src/` |
| Flask backend | `backend/` |
| PySpark modules | `bigdata/` |
| EDA + preprocessing | `analytics/` |
| Machine learning | `machine_learning/` |
| DuckDB query engine | `queries/` |
| GraphX implementation | `graphx/src/main/scala/cyber/ThreatGraphX.scala` |
| MongoDB / fallback integration | `database/mongo_client.py` |
| Cassandra CQL integration | `database/cassandra_client.py` |
| Big Data operation catalogue/runner | `database/operations_service.py` |
| Generated processed dataset | `data/processed/` |
| Analysis artifacts | `results/analysis/`, `results/graph/` |
| Architecture diagram | `documentation/architecture.md` |
| Algorithm explanations | `documentation/algorithms.md` |
| API examples | `documentation/api.md` |
| Testing instructions | `documentation/testing.md` |
| CLI runners / helpers | `run_pipeline.py`, `setup.ps1`, `start.ps1`, `stop.ps1`, `tools/` |
| Implemented vs proposed | `documentation/features.md` |
| Dataset findings | `documentation/dataset_profile.md` |

---

## 9. Important interpretation notes

- All dashboard figures are **computed from the attached labelled data** at pipeline run time. Nothing is hardcoded.
- The system analyses **historical labelled flows**. It does **not** claim live intrusion detection.
- EDA, preprocessing and ML use bounded samples from the Spark-curated Parquet so the UI stays responsive. Sample sizes are configurable with `EDA_SAMPLE_ROWS`, `ML_SAMPLE_ROWS` and `PREPROCESS_SAMPLE_ROWS`; values are still computed from real rows.
- Classification predicts the `Label` column. Regression intentionally predicts a continuous network measurement (default `flow_duration`), never a class label.
- Both classifiers and regressors split rows before imputation; medians and scaling are fitted only on training rows inside a scikit-learn `Pipeline`. Feature ranking/correlation pruning is also refitted on training rows for every strategy; the full-sample selected-feature list is not reused. The target-derived `is_malicious` column is explicitly excluded. Regression also excludes target-derived columns such as `flow_bytes_per_s` when predicting `flow_duration`.
- The Machine Learning page evaluates three strategies: stratified random split, group-based split (`source_endpoint` + `destination_port`, no group overlap), and unseen-day split (train complete Monday–Thursday files, test complete Friday files). It shows **original as-reported metrics beside freshly computed metrics**, a full strategy comparison (accuracy, precision, recall, F1, macro/weighted F1, AUC, train/test counts and limitation), held-out-day evidence (disjoint days, zero index overlap, absent scenarios) and a per-attack table. Unsupported attack classes remain visible and are never removed from accuracy, F1 or the confusion matrix. Every KPI, chart and comparison uses one audited run; API GET responses are `no-store`.
- AUC comes from genuine `predict_proba` values and is formatted identically in the chart legend, KPI cards and tables. Binary precision/recall/F1 are positive-class (`MALICIOUS`) values derived from the confusion matrix; weighted and macro averages are stored separately. Multiclass AUC uses one-vs-rest weighted averaging; classes absent from training are reported and excluded only from AUC, never silently removed from accuracy or F1. `accuracy_from_matrix = trace(confusion_matrix) / sum(confusion_matrix)` is checked against `accuracy_score(y_test, y_pred)` for every model. See [`documentation/ml_audit.md`](documentation/ml_audit.md).
- MongoDB and Cassandra are optional. The UI distinguishes `connected`, `fallback`, `not_configured`, `driver_missing`, `error` and `skipped` instead of presenting a successful result that did not happen.
- `Anomaly Triage` is a dataset-based Isolation Forest ranking, not an external threat feed.
- Graph vertices are `sig:<derived profile>` and `port:<destination port>` for the attached CSVs. These are honest projections, not IP addresses.
- GraphX triangle count uses the canonical undirected projection because GraphX requires `srcId < dstId`; this is documented in `documentation/algorithms.md`.

See [`documentation/testing.md`](documentation/testing.md) for verification commands and recorded results, and [`documentation/features.md`](documentation/features.md) for a candid implemented/proposed breakdown.

---

## 10. Distributable ZIP

`Cyber-Threat-Analysis.zip` is created in the parent folder. It contains the full source,
documentation, tests, helper scripts, computed JSON artifacts, graph exports, the bundled
GraphX launcher and Hadoop Windows helpers. It intentionally excludes:

- the eight original CIC-IDS2017 CSVs (they remain in `MachineLearningCVE`);
- `.venv/`, `frontend/node_modules/` and `frontend/dist/` (recreated by `setup.ps1` / `npm`);
- `__pycache__/`, `*.pyc`, local `.env` and transient `results/dev_servers.json`;
- generated `*.parquet` files in `data/curated/` and `data/processed/` (about 474 MB total,
  recreated by the pipeline and the advanced-artifact generator).

Small previews, all analysis JSON, the GraphX result and the report PDF are included, so the
dashboard can display the verified results immediately after installation. Run the pipeline
before using SQL query execution or retraining models in a fresh extract.
