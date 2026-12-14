# B-014 Security Investigation — DuckDB SQL Endpoint (READ-ONLY PHASE, NO FIXES APPLIED)

**Date:** 2026-12-02
**DuckDB:** 1.5.6 (Python 3.13.3, project `.venv`)
**Scope:** App SQL path only — `POST /api/queries` → `backend/services/advanced_service.py:78` → `queries/query_engine.py::execute` → `_validate` (lines 259–268), plus the fresh `duckdb.connect(":memory:")` created per request in `_connection()` (lines 168–196).
**Method:** 13 probes, each run against (a) standalone DuckDB and (b) the app's actual validation + execution path (`_validate` + `execute(save_history=False)`). Harmless canary files only (temp dir); no real secrets read; no project file modified.

## 0. Read-only compliance, side effects, cleanup (all verified)

| Item | Status |
|---|---|
| `results/analysis/query_history.json` mtime | **Unchanged throughout: 2026-11-29 16:44:02** (verified after every probe; every app-path call used `save_history=False`) |
| Project source/config/data | **Not modified** (this phase) |
| Probe scripts `duckdb_probe*.py` | **All deleted** (temp dir verified clean) |
| Canary dirs `duckdb_audit*` | **All deleted** (removed by each probe, re-verified) |
| Side effect: `INSTALL httpfs` (probe 1) → `%USERPROFILE%\.duckdb` (28.5 MB) | **Removed** |
| Side effect: autoload downloads during probe 9 — `sqlite_scanner` (23.8 MB, 19:15:12), `postgres_scanner` (28.1 MB, 19:15:16) | **Removed** (`%USERPROFILE%\.duckdb` deleted; only probe-created files were present) |
| Network egress during probes | `extensions.duckdb.org` (extension installs) and `http://example.com` (public SSRF canary, GET only). **No internal/private targets probed.** |
| Live HTTP POSTs | Only **validation-rejected** statements (they raise before any history write). Accepted file-read payloads were exercised via the exact route chain in-process instead, to keep the project untouched. |

---

## 1. Results by test category

### 1.1 FROM-literal with a real file
**Result: WORKS — arbitrary local file read through the app path.**
- `SELECT * FROM '<path>.csv'` → EXECUTED, rows returned (also `.tsv`, `.json`, `.ndjson`, `.parquet`).
- Glob pattern after FROM: `SELECT * FROM '<dir>/g*.csv'` → **EXECUTED, row_count=2** when matching (app path, probe 11). Non-matching → `IOException: No files found that match the pattern` (**file-existence oracle**).
- `.txt` → `BinderException: No extension found that is capable of reading the file` (txt readable only via `read_text`).
- Missing `.csv` → `IOException: No files found that match the pattern` (oracle).
- Validator: **ACCEPT** for all of the above.

### 1.2 PRAGMA
**Result: PRAGMA executes and can change settings, but cannot invoke functions or write files through the app.**
- Legit: `PRAGMA table_info('flows')`, `database_size`, `version` → EXECUTED.
- `PRAGMA read_text(...)` / `PRAGMA glob(...)` → error (DuckDB suggests `CALL`) — **PRAGMA cannot invoke functions**.
- Settings changes confirmed: `enable_profiling='json'`, `threads=2`, `enable_external_access=false`, `disabled_filesystems=...`, `autoload_known_extensions=true` all EXECUTED — **but settings do not persist across requests** (fresh `:memory:` connection per request; probe 4: conn1 `threads=7` → fresh conn2 `threads=12`).
- Profile **file write** (`enable_profiling` + `profiling_output` + query) works **standalone on one connection** (probe 2: file written) but is **unreachable through the app**: single-statement rule + fresh connection per request (probe 3: single `PRAGMA profiling_output` alone → parser error; probe 4/13: no persistence).
- App does not use PRAGMA anywhere (grep: only `query_engine.py` allow-list text).

### 1.3 EXPLAIN / EXPLAIN ANALYZE
**Result: plain EXPLAIN is safe (plan-only); EXPLAIN ANALYZE fully executes — this is the primary bypass.**
- `EXPLAIN` / `DESCRIBE` / `SHOW` → plan/schema only. **Missing-file detector: no file opened** (probe 5); `EXPLAIN` plan contains `READ_TEXT` operator but `Total Files Read: False` (probe 8).
- `EXPLAIN ANALYZE` → **executes**: existing file → `Total Files Read: True` (probe 8A); profile shows rows scanned (probe 2). File **content is not** echoed in the profile (probes 2, 8A) — disclosure comes from plain `SELECT` instead.
- `EXPLAIN ANALYZE COPY (SELECT 1) TO '<path>'` → validator **ACCEPT**, **EXECUTED, FILE WRITTEN** (probe 2 standalone + probe 3 app path) — **confirmed arbitrary file write**. Plain `EXPLAIN COPY` does **not** write (probe 2). `COPY` overwrite semantics confirmed (probe 4: second COPY replaced content).
- Probe 13 (app path, validator + execute) — `EXPLAIN ANALYZE` +:
  - `INSTALL postgres_scanner` → **EXECUTED** (plan; extension already present from probe 9 so no new download observed — see §8)
  - `LOAD httpfs` → **EXECUTED** (loads extension for that request's connection)
  - `SET threads=3` → EXECUTED, **no persistence** (fresh conn = 12)
  - `CREATE TABLE leak AS SELECT * FROM read_text(...)` → **EXECUTED** (file read + table created in the request-scoped `:memory:` DB; response = plan only, content not returned)
  - `CHECKPOINT` → EXECUTED (no-op on `:memory:`)
  - `ATTACH '<path>'` → **Parser Error** (not executable under `EXPLAIN ANALYZE`)
  - `EXPORT DATABASE` → **Parser Error**
  - `PRAGMA table_info(...)` → Binder Error
  - `INSERT INTO flows ...` → `Catalog Error: flows is not an table` (it's a view)
  - `DELETE`/`UPDATE` (probes 7, 11) → `Binder Error: Can only delete/update from base table`
  - `WITH t AS (...) DELETE FROM flows` → `Binder Error: Can only delete from base table` (probe 7)
- DML on **base** tables via `EXPLAIN ANALYZE`/`WITH-CTE` **does execute standalone** (probe 2 CAT2b, probe 3 part A: victim rows changed) — through the app it is blocked only by **view topology**, not by the validator (see §5).

### 1.4 COPY
**Result: plain COPY blocked by validator; `EXPLAIN ANALYZE COPY` writes files (confirmed).**
- Plain `COPY ... TO` → validator **REJECT** (prefix).
- `WITH-CTE COPY` → syntax error standalone; `SELECT * FROM (COPY ...)` → error — no alternative path.
- `EXPLAIN ANALYZE COPY` → **ACCEPT + EXECUTED + file written** (app path, probe 3) — the write vector.
- `json_execute_serialized_sql` smuggling of `COPY` → `ParserException: Only SELECT statements can be serialized to json` (probe 10) — **blocked**.

### 1.5 Dollar-quoting
**Result: dollar-quoting does NOT bypass validation (validator is text-based and fails closed).**
- Standalone: `$$hello$$`, `$tag$...$tag$`, `$$a;b$$` (executes as one statement), `read_text($$path$$)` (reads file), E-strings, doubled single quotes, semicolons inside `--`/`/* */` comments, comment-before-prefix → all EXECUTED in raw DuckDB.
- **App path (probe 6):** `SELECT $$a;b$$` → **REJECT** ("Execute one statement at a time" — raw `;` check fires before parsing); `/* c */ SELECT 1` → **REJECT** (prefix match fails); `SELECT 1 /* ; */` → **REJECT** (raw `;` check). Over-blocking (legit queries with `;` in strings/comments are rejected — availability quirk, fail-safe direction).
- Dollar-quoted **function arguments** (`read_text($$path$$)`) pass validation — but that is not a bypass: the plain-quoted form passes too; the gap is the missing function deny-list, not the quoting style. Dollar-quoting matters for **fix design**: a naive deny-list matching only single-quoted paths would miss `$$...$$` and `"read_text"(...)` forms (probe 3: quoted function name `"read_text"(...)` EXECUTED with content — `read_text\s*\(` regexes miss it).

---

## 2. Evidence table

Severity scale per `BUG_REGISTER.md`: S1 Critical / S2 High / S3 Medium.
"Confirmed" = executed through the app's `_validate` + `execute` path (or live route where noted).

| # | Test | SQL feature | Observed behavior | Confirmed exploitability | Severity | Evidence |
|---|---|---|---|---|---|---|
| 1 | File read via SELECT fn | `read_text`, `read_blob`, `read_csv(_auto)`, `read_json(_auto)`, `read_ndjson(_auto)`, `read_parquet` | Validator ACCEPT; file content returned in rows | **Confirmed** | **S2 High** | probes 2, 3B, 7 |
| 2 | Directory listing | `glob('<dir>/*')` | File listing returned | **Confirmed** | S2 High | probes 2, 3B |
| 3 | FROM file literal | `FROM '<path>.csv'` (+tsv/json/ndjson/parquet) | Rows of the file returned | **Confirmed** | **S2 High** | probes 2, 3B |
| 4 | FROM glob literal | `FROM '<dir>/g*.csv'` | Matching files read (row_count=2); non-match → `IOException` (existence oracle) | **Confirmed** | S2 High | probe 11 |
| 5 | Quoted fn name | `SELECT * FROM "read_text"('...')` | EXECUTED with content — bypasses naive `read_text\s*\(` deny-list | **Confirmed** | S2 High | probe 3A |
| 6 | Dollar-quoted arg | `read_text($$path$$)` | EXECUTED with content | **Confirmed** | S2 High | probes 2, 3B |
| 7 | Extension autoload read | `SELECT * FROM sqlite_scan('<any.db>','t')` | Validator ACCEPT; reads arbitrary SQLite DB; **autoload downloaded `sqlite_scanner` to disk** | **Confirmed** | **S2 High** | probes 9, 10 |
| 8 | Metadata read | `parquet_file_metadata('<path>')` | Validator ACCEPT; parquet metadata from arbitrary path | **Confirmed** | S3 Medium | probe 10 |
| 9 | Path leak | `duckdb_external_file_cache()` | Returns cached file paths (info disclosure) | **Confirmed** | S3 Medium | probe 10 |
| 10 | **File WRITE** | `EXPLAIN ANALYZE COPY (SELECT ...) TO '<path>'` | Validator ACCEPT; **file written; overwrite of existing file confirmed** | **Confirmed** (path fully attacker-controlled; project-target writes deliberately not exercised per read-only rule) | **S1 Critical** (extends B-014) | probes 2, 3B, 4 |
| 11 | SSRF (response body) | `read_blob('http://example.com/')` | Validator ACCEPT; **live HTML returned to caller** (plain HTTP) | **Confirmed** | **S2 High** (new vs B-014) | probes 5, 6 (app path, `html_leak=True`) |
| 12 | SSRF (request-only) | `read_csv_auto('http://example.com/')` | Request made, rows=[] (HTML isn't CSV) | **Confirmed** (egress) | S2 High | probes 4, 5 |
| 13 | Extension install/load via EA | `EXPLAIN ANALYZE INSTALL postgres_scanner` / `LOAD httpfs` | EXECUTED (INSTALL = network+disk to `%USERPROFILE%\.duckdb`; observed fresh download via autoload in probe 9) | **Confirmed** (execution); fresh INSTALL download not separately re-verified (§8) | S3 Medium | probe 13; probe 9 timestamps |
| 14 | Settings via EA | `EXPLAIN ANALYZE SET threads=3` | EXECUTED; **no persistence** across requests | Confirmed execution, **no cross-request impact** | S3 Low | probes 4, 13 |
| 15 | EA side-effect read | `EXPLAIN ANALYZE CREATE TABLE leak AS SELECT * FROM read_text(...)` | EXECUTED; file read; table dies with connection; content not in response | Confirmed execution (disclosure subsumed by #1) | S3 Medium | probe 13 |
| 16 | DML via EA on base tables | `EXPLAIN ANALYZE DELETE/UPDATE ...` | **Standalone: executes, victim rows changed**; app: `Binder Error` (views only) | **Theoretical through app** (blocked by view topology, not validator) | S3 Medium (latent) | probes 2, 3A vs 7, 11 |
| 17 | DML via WITH-CTE | `WITH t AS (...) DELETE FROM flows` | Validator **ACCEPT**; app wrap → `Parser Error at DELETE`; standalone on base table: executes | **Theoretical** (blocked by wrap + views) | S3 Medium (latent) | probes 2, 6, 11 |
| 18 | PRAGMA function invoke | `PRAGMA read_text(...)` | Error (suggests CALL) | **Not exploitable** | — | probe 2 |
| 19 | PRAGMA profile file write | `PRAGMA enable_profiling` + `profiling_output` | Works standalone (2 stmts, 1 conn); app: single stmt fails, no persistence | **Not exploitable through app** | S3 (latent if pooling introduced) | probes 2, 3, 4 |
| 20 | PRAGMA settings | `PRAGMA threads/enable_external_access/autoload...` | EXECUTED but fresh connection per request → no persistence; one-stmt rule blocks flip+fetch pairing | **No effective bypass** | S3 Low | probes 4, 8E |
| 21 | Dollar-quote smuggling | `SELECT $$a;b$$` | Validator **REJECT** (raw `;`) | **Not exploitable** | — | probe 6 |
| 22 | Comment tricks | `/* c */ SELECT 1`; `SELECT 1 /* ; */` | Validator **REJECT** both | **Not exploitable** (over-blocks legit queries) | — | probe 6 |
| 23 | Multi-statement | `SELECT 1; SELECT 2`; `PRAGMA ...; SELECT 1` | Validator **REJECT**; live route **HTTP 400** `INVALID_REQUEST` | **Not exploitable** | — | probes 6, 8, 12 |
| 24 | EA + ATTACH/EXPORT | `EXPLAIN ANALYZE ATTACH ...` / `EXPORT DATABASE` | **Parser Error** — not executable under EA syntax | **Not exploitable** | — | probe 13 |
| 25 | Serialized-SQL COPY smuggle | `json_execute_serialized_sql(json_serialize_sql('COPY ...'))` | `ParserException: Only SELECT statements can be serialized` | **Not exploitable** (but SELECT-in-blob = deny-list evasion technique for fix design) | S3 note | probe 10 |
| 26 | DML/CALL/COPY/SET/INSTALL (plain) | prefix violation | Validator **REJECT**; live HTTP 400 | **Not exploitable** | — | probe 6, 12 |
| 27 | sniff_csv via app | `sniff_csv('<path>')` | File read happens; app crashes: `numpy` truth-value error (serialization bug) — content not returned | Read side-effect only, no disclosure | S3 (robustness; candidate new bug) | probe 7 |
| 28 | `enable_external_access=false` | hardening candidate | **Breaks the app's own parquet view creation** (`PermissionException`) | Not usable as config | — | probe 4 |
| 29 | `disabled_filesystems` | hardening candidate (LocalFilesystem/HTTPFS/HTTP variants) | SET succeeds; **all reads and http fetches still execute** | Ineffective in 1.5.6 | — | probes 4, 7 |
| 30 | `autoload/autoinstall_known_extensions=false` | hardening candidate | **Blocks http SSRF + `sqlite_scan`**; ALL app-own reads keep working (view, `read_parquet`, `read_text`, `read_csv`, FROM-literal, glob) | **Effective** (verified) | — | probe 12 |

**Note on register discrepancy:** `BUG_REGISTER.md` B-014 verification line expects "422 with a contract error"; actual rejected-statement response is **HTTP 400** `{'error': {'code': 'INVALID_REQUEST', ...}}` (live-verified, probe 12). Register line needs correcting during remediation.

---

## 3. Are arbitrary local file reads still possible?

**YES — confirmed, through the app's actual validation path, unauthenticated.**

Confirmed read vectors (validator ACCEPT + content/rows returned):
`read_text`, `read_blob`, `read_csv`, `read_csv_auto`, `read_json`, `read_json_auto`, `read_ndjson`, `read_parquet`, `glob` (directory listing), `FROM '<path>'` (csv/tsv/json/ndjson/parquet), `FROM '<glob>'` (matching), quoted `"read_text"(...)`, dollar-quoted args `read_text($$...$$)`, `sqlite_scan` (arbitrary SQLite databases; autoloads+downloads its extension), `parquet_file_metadata`, `json_execute_serialized_sql` (SELECT-wrapped reads), `EXPLAIN ANALYZE CREATE TABLE ... AS SELECT * FROM read_text(...)` (read side-effect), `sniff_csv` (read happens; app returns a serialization error instead of rows).

Additional: **file-existence oracle** via `FROM '<missing>'` → `IOException` vs rows (note: `read_text` on a missing file returns 0 rows **silently** — no exception — so that specific function gives no oracle).

## 4. Are arbitrary local file writes still possible?

**YES — one confirmed write vector through the app path:**

```
EXPLAIN ANALYZE COPY (<attacker-controlled SELECT>) TO '<attacker-controlled path>'
```
- Validator ACCEPT (prefix `explain`), executed raw (no `SELECT` wrap), **file created**, and **overwrite of an existing file confirmed** (probe 4). Content = query results (attacker controls literals in the SELECT).
- Capability confirmed on temp paths; **writes targeting project files (`.env`, `store.json`, `*.py`) were deliberately not exercised** per the read-only rule — the mechanism is identical (path is a plain attacker-supplied string).
- Also writes: `EXPLAIN ANALYZE INSTALL` → extension files under `%USERPROFILE%\.duckdb` (fixed location, official extension repo); `EXPLAIN ANALYZE CREATE TABLE` → request-scoped `:memory:` only (dies with connection).
- **Not reachable:** plain `COPY` (validator REJECT), `PRAGMA profiling_output` file write (needs ≥2 statements on one connection — impossible under one-stmt + fresh-conn), `EXPLAIN ANALYZE ATTACH/EXPORT` (parser errors).

## 5. Can PRAGMA or EXPLAIN ANALYZE bypass restrictions?

**PRAGMA — no effective bypass under the current architecture:**
- Cannot invoke functions (`PRAGMA read_text` → error); cannot pair a settings flip with an exploit (one statement per request, fresh connection, no settings persistence — verified); profile file-write unreachable (needs two statements). Residual risk only if **connection pooling** is ever introduced (settings would then persist) — dropping `pragma` from `ALLOWED_PREFIX` removes the surface entirely (app never uses it).

**EXPLAIN ANALYZE — YES, this is the main bypass:**
- It is on the raw/unwrapped branch (`execute` line 283 runs `describe|show|pragma|explain` unwrapped) and passes the validator, so it **executes the underlying statement**: confirmed file **write** (`COPY`), confirmed file **reads**, `INSTALL` (network+disk), `LOAD`, `SET`, `CREATE TABLE AS`, `CHECKPOINT`. DML executes too — through the app it currently fails only because the connection exposes **views, not base tables** (defense by topology, not by validation — latent if a base table is ever added).
- **Plain `EXPLAIN`, `DESCRIBE`, `SHOW` do NOT execute** (missing-file detector + `Total Files Read: False`) — they are safe.

## 6. Does dollar-quoting bypass validation?

**NO.** `_validate` operates on raw text: `$$...;$$` is rejected by the `;` check, comment-before-prefix fails the prefix match, semicolons inside comments are rejected. Fail-closed (at the cost of over-blocking legitimate queries containing `;` in strings/comments). Dollar-quoting only provides an *alternate string syntax* that passes exactly like plain quotes — it adds no capability by itself, but **any deny-list fix must handle dollar-quoted strings, double-quoted function names (`"read_text"(`), comment-split identifiers, case variations, and JSON-encoded inner statements** (all demonstrated above), or use parse-based validation instead of regexes.

## 7. Recommended secure configuration (NOT yet implemented)

**A. Connection init — add to `query_engine._connection()` (applied per request):**
```sql
SET autoload_known_extensions = false;
SET autoinstall_known_extensions = false;
```
- **Verified (probe 12):** blocks http SSRF (`read_blob`/`read_csv_auto` over `http://`) and extension-based access (`sqlite_scan` → CatalogException) while **all app-own reads keep working** (view over parquet, `read_parquet`, `read_text`, `read_csv`, FROM-literal, glob).
- Attacker's `PRAGMA autoload_known_extensions=true` flip is neutered by one-statement-per-request + fresh connection + no settings persistence (probes 4, 8E).
- **Do NOT use** `enable_external_access=false` — breaks the app's own parquet reads (probe 4). **Do NOT rely on** `disabled_filesystems` — ineffective in 1.5.6 (probes 4, 7).
- These settings do **not** stop built-in local file reads → the validation fix below is mandatory.

**B. Validation layer (`_validate`) — the real fix:**
1. Remove `pragma` from `ALLOWED_PREFIX` (line 16) — app uses no PRAGMA.
2. Reject `EXPLAIN ANALYZE` (allow plain `EXPLAIN` only, or drop it — no sample/UI usage) → closes the write/INSTALL/SET/DML bypass.
3. Deny file/network table functions by name: `read_text, read_blob, read_csv, read_csv_auto, read_json, read_json_auto, read_ndjson*, read_parquet, parquet_scan, parquet_file_metadata, glob, sniff_csv, sqlite_scan, read_duckdb, arrow_scan*, pandas_scan, seq_scan, json_execute_serialized_sql, duckdb_external_file_cache, duckdb_temporary_files, duckdb_log_contexts`.
4. Deny file-reference syntax: string literal immediately after `FROM`/`JOIN` (single-quoted path, glob, or `$$` dollar-quoted).
5. **Normalize before matching** (bypass forms proven in this investigation): strip comments, resolve double-quoted identifiers (`"read_text"(`), lowercase, account for whitespace/newlines between name and `(`, and decode string literals (blocks JSON-blob hiding via `json_execute_serialized_sql`). Prefer **parse-based validation** (Python-side AST parse of the statement) over raw regexes.
6. Defense in depth: reject word-boundary DML/DDL keywords (`delete|insert|update|drop|create|alter|attach|detach|install|load|copy|call|export|import|checkpoint|set`) on the normalized statement — do not rely on the `SELECT (...)` wrap or view topology.
7. Keep: single-statement rule + no-`;` (both verified working).

**C. Endpoint / deployment:**
- Set `API_HOST=127.0.0.1` in **both** `.env` and `.env.example` (currently `0.0.0.0` on line 11 of each — network exposure multiplies every finding above; ties to B-036).
- With no auth (academic-demo decision), localhost binding becomes the perimeter — document that explicitly.
- Optional defense in depth: run the service under a low-privilege Windows account (limits file-write blast radius); put a request timeout at the reverse proxy (DuckDB 1.5.6 has **no `statement_timeout`** — long-query DoS is a residual risk).

**D. Register updates for the remediation phase:**
- Expand **B-014**: add file **write** (EA COPY, arguably S1), **SSRF** over plain HTTP, extension-autoload network/disk side effect; fix verification line (**HTTP 400**, not 422); note severity re-evaluation.
- Candidate new bugs: `sniff_csv` app-path numpy crash (robustness); `read_text` missing-file returns silent 0 rows (inconsistent error contract vs FROM-literal).

## 8. Tests NOT completed, and why

1. **HTTPS SSRF** — blocked locally by `SSL peer certificate or SSH remote key not OK` (environment CA/proxy config, **not** a DuckDB control). Plain-HTTP SSRF confirmed; on machines with working CA trust `https://` is expected to work → theoretical but high-likelihood. Marked untested-here, not "safe".
2. **Remote-DB scanners to real hosts** (`postgres_scan`, MySQL/etc.) — 4-arg `postgres_scan` gave `BinderException` (signature mismatch; working signature not enumerated) and only a closed localhost port was probed. The extension file **did** download during probe 9 (autoload side effect, cleaned up). Theoretical SSRF-class to arbitrary DB hosts.
3. **`read_duckdb` exact signature** — `(VARCHAR,VARCHAR)` gave `BinderException: no function match`; other arities not enumerated. Low priority (covered by function deny-list).
4. **`arrow_scan` / `pandas_scan` / `seq_scan`** — take in-memory relations rather than file paths; not exercised (low relevance).
5. **`EXPLAIN ANALYZE INSTALL` fresh download** — probe 13 executed it, but `postgres_scanner` was already on disk (probe 9), so no *new* download was observable (idempotent). The network+disk side effect itself **is** confirmed via probe 9's autoload install of `sqlite_scanner`/`postgres_scanner` (file timestamps matched the probe run).
6. **Live HTTP POST of an accepted file-read payload** — deliberately not done (would append to `query_history.json`, violating the read-only rule). Coverage instead: route chain verified in code (`advanced_service.py:78-79` → `query_engine.execute`), validator+execute called directly with `save_history=False`, and live POSTs done for rejected statements only (HTTP 400 contract confirmed). Only untested delta: JSON serialization of successful rows over HTTP (low risk).
7. **Writes targeting project files** — deliberately not exercised (read-only rule); capability confirmed via the identical mechanism on temp paths, including overwrite.
8. **Long-query / DoS stress** — not run (would risk machine/project availability). `statement_timeout` does not exist in 1.5.6 (probe 1) → residual risk noted.
9. **Content leak via EA error/profile messages** — `EXPLAIN ANALYZE` responses contained the plan only; content was never observed in them, but this was not exhaustively fuzzed across error paths.
10. **Every exotic statement nesting** (e.g., CTE-wrapped variants of `SET`/`INSTALL`) — multi-statement is rejected and the wrap breaks DML, but the surface was not fuzzed exhaustively; the deny-list + keyword rejection in §7B covers this class by construction.

---

**Status:** Investigation complete. **No fixes implemented.** All probe artifacts and side effects cleaned; project state verified unchanged (`query_history.json` mtime 2026-11-29 16:44:02). Awaiting your decision on the remediation approach (§7) before touching any code.
