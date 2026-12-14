# IMPLEMENTATION_LOG.md — Cyber Threat Analysis

**Authorization:** 2 December 2026 — implementation approved per five decisions:
1. Preserve raw data; make dedup deterministic + documented
2. Remove regression target-proxy leakage
3. Make ML model/target controls functional
4. No mandatory auth (academic demo accessibility)
5. Comprehensive .gitignore without deleting reproducibility assets

**Rules in force:** no rebuild, no deletion of working functionality, no mock data, no raw CSV modification, no fabricated metrics, no Docker/Ubuntu, no indiscriminate dependency upgrades.

---

## STEP 1 — PROTECT THE ORIGINAL (2026-12-02)

### Backup
| Item | Value |
|---|---|
| Location | `C:\Users\vidis\Desktop\CTA_BACKUP_20261202_145543` (outside project dir) |
| Method | `robocopy /E` excluding `.venv`, `node_modules`, `__pycache__`, `.pytest_cache`, `target` |
| Result | 67 dirs, **241 files, 1.309 GB, 0 failed** (exit 1 = success) |
| Manifest | `BACKUP_MANIFEST.tsv` (241 entries: size, mtime, relative path) |
| Source integrity | `BACKUP_SHA256.txt` — SHA256 of 146 source/config files |
| Raw dataset integrity | `Cyber-Threat-Analysis\RAW_DATASET_SHA256.txt` — SHA256 of all 8 raw CSVs (to prove non-modification at the end) |

Dependency manifests preserved in backup: `requirements.txt`, `frontend\package.json`, `frontend\package-lock.json`, `.env.example`, `graphx\build.sbt`, `graphx\project\build.properties`. `.venv`/`node_modules` intentionally excluded (rebuildable; 857 MB + 174 MB impractical).

### Environment facts recorded pre-change
- Free disk: 312.6 GB · Python 3.13.3 (system) · Node v24.19.0 / npm 11.17.0
- **Java: NOT FOUND on PATH** (blocks Spark/GraphX — to be handled in Phase 0)
- Broken `.venv`: launcher → `C:\Users\bibha\...\Python313\python.exe` (missing)
- System Python missing: `pyspark, duckdb, pymongo, dotenv, cassandra`
- No `.env` present; `.env.example` has foreign `DATA_DIR`

---
