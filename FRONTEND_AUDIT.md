# FRONTEND_AUDIT.md — Design & Functionality Audit

**Scope:** `Cyber-Threat-Analysis\frontend\src\` (10 pages, components, lib, hooks)
**Date:** 2 December 2026 · read-only · **Target direction:** premium, dark cybersecurity SOC platform

---

## 1. Routing & Navigation

### Current routes (`src\App.jsx:19-33`)
| Route | Page | Status |
|---|---|---|
| `/` | → redirect `/overview` | ✅ |
| `/overview` | Overview | ✅ |
| `/datasets` | Datasets | ✅ |
| `/attacks` | Attacks | ✅ |
| `/network` | NetworkGraphPage | ✅ |
| `/threats` | ThreatIntelligence | ✅ |
| `/bigdata` | BigDataAnalytics | ✅ |
| `/machine-learning` | MachineLearning | ✅ |
| `/queries` | QueryExplorer | ✅ |
| `/data-lab` | DataAnalysisLab | ✅ |
| `/reports` | Reports | ✅ |
| `*` | → redirect `/overview` | ⚠ No 404 page — typos silently land on Overview |

**All 10 documented pages exist and are wired.** Sidebar links in `AppLayout.jsx` match routes (verified). Issues:

1. **Full-page reloads:** `Overview.jsx:306-308` uses `<a href="/datasets">` (native anchor) instead of router `Link` → hard reload, loses presentation mode/state. (B-033)
2. **No NotFound route** — `*` redirect hides broken bookmarks/links. (B-033)
3. **`frontend\README.md:49-57` documents only 7 routes** — missing `/machine-learning`, `/queries`, `/data-lab`. (B-036)
4. Header “Play” button (`AppLayout.jsx:277-284`) is decorative — no `onClick` action. (C-006)

---

## 2. API Integration (`src\lib\api.js`)

- `API_BASE` = `VITE_API_URL || 'http://localhost:5000'` — absolute; the Vite proxy (`vite.config.js:8-13`) is **never exercised**; all traffic is cross-origin via Flask-CORS. `frontend\README.md:20` claiming “Vite proxies /api” is wrong. (B-036)
- **Dead client functions (never called by any page):** `api.analyze` (`:168`, Overview uses `/pipeline/run` alias instead), `runClassification`, `runRegression`, `bigdataOperationsStatus` (`:177`). Meanwhile README claims the ML page uses `/api/classification`+`/api/regression` — actually **DataAnalysisLab** does; ML page only uses `/api/ml/config` + `/api/ml/evaluations`. (B-033, B-036)
- **Never-called backend route:** `GET /api/reports/file/<filename>` exists server-side but no client function references it → generated PDFs can't be downloaded (B-005).
- **Error handling:** `readError()` normalizes `{error:{code,message}}` ✅. Pages generally render `ErrorState` — except where errors are swallowed (B-009) or gate the whole page (B-008).
- **No request-level retry/backoff**; health poll every 30 s (`AppLayout.jsx:151`).

### Per-page endpoint map (verified)
| Page | Endpoints | Notes |
|---|---|---|
| Overview | `/overview`, `/datasets`, `POST /pipeline/run`, `/pipeline/status/<id>` | refetch closes dialog (B-010) |
| Datasets | `/datasets`, `/datasets/preview`, `POST /datasets/upload`, `/preprocessing` | |
| Attacks | `/attacks` | |
| Network | `/graph` | |
| Threats | `/threats` | |
| BigData | `/bigdata`, `/bigdata/operations`, `POST …/run` | `graph.error` swallowed (B-009); `/operations/status` unused |
| ML | `/ml/config`, `/ml/evaluations`, `POST /ml/evaluations/run` | buttons ignore selections (B-006) |
| Queries | `/queries`, `POST /queries`, `POST /queries/export` | refetch wipes results (B-010) |
| Data Lab | `/eda`, `/preprocessing`, `/classification`, `/regression`, `/anomalies`, `/bigdata`, `/graph` | all-or-nothing gate (B-008); fake `0.00%` (B-007) |
| Reports | `/reports`, `/reports/export`, `POST /reports/pdf` | PDF download missing (B-005) |

---

## 3. Page-by-Page Design Audit

Design tokens in use: `graphite #171D19`, `sidebar #1A211C`, `card #202820`, `elevated #273129`, `line #303B31`, `sage #A8CC7A`, `gold #D9A94F`, `rose #D66B83`, `ink #F1F3ED`, `muted #A3ACA1` (`tailwind.config.js:6-22`) — a coherent graphite/sage base. The problems are **drift away from it**.

### Overview (`Overview.jsx`, 17.7 KB)
- ✅ Strongest page: KPI cards, stacked day chart, port/source tables, run-pipeline dialog with progress.
- ⚠ `<a href>` full reload on “Explore datasets” (`:306-308`) — B-033.
- ⚠ Run dialog unmounts on refetch (B-010).
- ⚠ “Rows retained” ring uses `|| 0`-style fallbacks; missing data shows `0%` rather than empty state (same class as B-007).

### Datasets (`Datasets.jsx`, 16.6 KB)
- ✅ Table, preview modal, upload with progress; duplicate-header notice is a nice honesty touch.
- ⚠ Upload errors surface only as toast text; no size/timeout guidance.
- ⚠ Preview modal not keyboard-trapped (Radix Dialog default is fine; verify focus return).

### Attacks (`Attacks.jsx`, 10.4 KB)
- ✅ Category bar + day/port breakdowns consistent with tokens.
- ⚠ Tables lack empty states when `attack_distribution` is `[]` (renders header-only table).
- ⚠ Category colors: no dedicated per-attack palette — all bars fall back to sage/gold alternation, making 14 categories hard to tell apart in legends.

### Network Graph (`NetworkGraphPage.jsx` + `components\NetworkGraph.jsx`, 23.5 KB)
- ✅ Real Cytoscape render, filters, layouts, GraphX node panel, no-IP disclaimer displayed.
- 🔴 **Legend contradicts rendering:** legend “Profile” swatch = gold border (`:373`) but `sig` nodes are styled sage border (`:167`); benign/malicious legend bars (`bg-sage/70`, `bg-rose`) don't match node treatment (malicious = rose **border**, node fill stays dark). Users cannot map legend→graph. (C-005)
- ⚠ Fixed overlay text at `text-[10px]` on `right-3 top-3` can overlap node labels at small widths; no responsive reposition.
- ⚠ No loading skeleton while `/graph` (2 MB payload) arrives — blank canvas in the meantime.
- ⚠ No error state if `/graph` fails (falls through to empty graph).

### Threat Intelligence (`ThreatIntelligence.jsx`, 12.6 KB)
- ✅ Risk-ranked table + investigation cards, good density.
- 🔴 Headline card “Highest-risk communication profile” shows a **non-maximal** risk (B-017) — visually prominent, factually wrong.
- ⚠ `attack_labels` badge list includes `BENIGN` (backend R-021) → misleading chips.
- ⚠ Risk-score color scale not defined in tokens (inline hex risk ramp).

### Big Data Analytics (`BigDataAnalytics.jsx`, 19.6 KB)
- ✅ Stage timings, benchmarks, engine operation catalogue with run buttons, GraphX status.
- 🔴 `graph.error` swallowed → GraphX metrics card silently empty (B-009).
- ⚠ Spark config table dumps raw env vars (`spark.executor.memory` etc.) — needs grouping/labels for a premium feel.
- ⚠ Engine status relies on catalogue `ready:true` which is always true (backend B-028) → UI can show “ready” for unavailable engines.
- ⚠ `text-[9px]`-class micro labels appear here (C-003).

### Machine Learning (`MachineLearning.jsx`, 54.5 KB — largest page)
- ✅ Richest content: strategy comparison table, held-out-day evidence, per-attack status groups, ROC/confusion/residual charts, leakage-control notes. Honest degradation display (68.63% vs 99.79%) is exactly what the brief requires — **preserve it**.
- 🔴 Both “Run training” buttons and “Run full audit” call the same endpoint; model/target `Select`s are decorative (B-006).
- ⚠ All-or-nothing page gate: one failed call → entire page error (same pattern as B-008).
- ⚠ **No empty states** on 5 tables (only the two result blocks have `EmptyState`); before first run, tables render header-only.
- ⚠ 54 KB single file with mixed concerns — the main code-split candidate (R-029).
- ⚠ Typography drift: `text-[10px]` labels, `text-[11px]` captions mixed with `text-sm` in the same card (C-003).
- ⚠ Off-theme hex at `:74` (C-002).

### Query Explorer (`QueryExplorer.jsx`, 14.6 KB)
- ✅ SQL editor, sample chips, history, timing, CSV export; honest 422 error display.
- 🔴 Refetch clears the result grid mid-interaction (B-010).
- ⚠ No SQL syntax highlighting / line numbers (monospace textarea only) — acceptable, but a premium SQL panel would use CodeMirror/Monaco (bundle cost trade-off).
- ⚠ Missing-column responses render raw DuckDB binder errors — good for honesty, needs a friendlier wrapper with the technical detail collapsed.

### Data Analysis Lab (`DataAnalysisLab.jsx`, 28.3 KB)
- 🔴 Fabricated `0.00%` StatCards when artifacts missing (B-007).
- 🔴 All-or-nothing 7-fetch error gate blanks all 5 tabs (B-008).
- ⚠ 9+ tables/cards without empty states.
- ⚠ Off-theme color at `:63` (C-002).
- ⚠ Tabs mix EDA + preprocessing + ML + big-data + graph — content-rich but the tab strip gives no indication of which sections have data.

### Reports (`Reports.jsx`, 12.7 KB)
- ✅ Export cards, chart-capture pipeline, PDF generation with busy states.
- 🔴 Generated PDFs show `—` instead of a Download button (B-005).
- ⚠ Chart capture cap of 12 vs 24 registered charts — silent omission (B-034).
- ⚠ No progress indication during PDF generation beyond a disabled button (PDF takes seconds with base64 charts).

---

## 4. Design-System Consistency Findings

| Area | Finding | Evidence |
|---|---|---|
| **Font** | `Inter` declared (`tailwind.config.js:36`) but **never loaded** — no `@import` in `index.css`, no `<link>` in `index.html` → renders in system Segoe UI stack. Premium typography claim unfulfilled. | `index.html:1-14`, `index.css` (no `@import` found) |
| **Colors** | Core tokens coherent; drift via raw hexes (`#0f172a`, `slate-800`, `#5F6B5F`) and `bg-slate-*` Tailwind defaults that don't exist in the graphite palette. | `DataAnalysisLab.jsx:63`, `MachineLearning.jsx:74`, `ui/table.jsx:16` |
| **Accent tones** | `accent.cyan/blue/green` are **all `#A8CC7A`**; `violet/amber` both gold — the “tone” system is 3 colors masquerading as 6. StatCard tones therefore don't differentiate. | `tailwind.config.js:24-30`, `StatCard.jsx:5-12` |
| **Typography scale** | At least 7 sizes in active use (`text-[9px]`, `text-[10px]`, `text-[11px]`, `text-xs`, `text-sm`, `text-base`, `text-lg`…) with inconsistent pairing inside single cards; heading jumps h1→h3 with no h2 in several pages. | pages + `card.jsx:20` |
| **Spacing** | Card grids vary: `gap-4 sm:grid-cols-2 xl:grid-cols-4` (Data Lab) vs `gap-5` (ML) vs `space-y-6` (Overview) — three spacing rhythms across pages. | page headers |
| **Empty/loading/error** | `LoadingState`/`ErrorState`/`EmptyState` primitives exist and are used on most pages — but **inconsistently**: Data Lab & ML tables lack empty states; charts have no per-chart loading (only page skeletons); `ChartSkeleton` defined but never used. | `components\common\PageStates.jsx`, `ui\skeleton.jsx:17` |
| **Tables** | Shared `ui/table.jsx` is token-based ✅, but pages hand-roll header classes (`text-[10px] uppercase tracking-wider`) instead of a table-header component. | multiple |
| **Charts** | `chartTheme.js` provides a consistent dark ECharts palette ✅. `chartRegistry.js` powers PDF capture ✅. No per-chart error/empty option wrappers — charts silently render empty when data is `[]`. | `lib\chartTheme.js` |
| **Motion** | Tailwind keyframes (`fade-in`, `pulse-soft`) exist and are used sparingly ✅ — good. | `tailwind.config.js:41+` |

---

## 5. Missing Loading / Empty / Error States (summary)

| Page | Loading | Empty | Error | Notes |
|---|---|---|---|---|
| Overview | ✅ | ⚠ zeros instead of em dash on some cards | ✅ | B-007-class fallbacks |
| Datasets | ✅ | ✅ | ✅ | |
| Attacks | ✅ | ❌ header-only tables | ✅ | |
| Network | ❌ blank canvas | ⚠ shows empty graph, no message | ❌ | 2 MB payload, no progress |
| Threats | ✅ | ⚠ | ✅ | |
| BigData | ✅ | ✅ | ⚠ | graph section bypasses gate (B-009) |
| ML | ✅ | ❌ 5 tables | ✅ | page-wide gate |
| Queries | ✅ | ✅ | ✅ (422 shown) | refetch wipes (B-010) |
| Data Lab | ✅ | ❌ 9 sections | ⚠ all-or-nothing (B-008) | fake 0.00% (B-007) |
| Reports | ✅ | ✅ | ✅ | PDF download (B-005) |

---

## 6. Nonfunctional Controls (confirmed)

1. ML model `Select` + regression target `Select` — no effect on “Run training” (B-006).
2. Header Play button — no handler (C-006).
3. PDF rows in Generated files — no Download action (B-005).
4. “Explore datasets” link — full reload instead of SPA nav (B-033).
5. Data Lab refresh buttons call `refetch` → page-wide skeleton flash (B-010 pattern).

---

## 7. Performance / Bundle

- Production chunk: **2,013,210 bytes** single file (`frontend\dist\assets\index-DckdaZAb.js`) — no route splitting; full echarts + cytoscape + 54 KB ML page loaded on first paint. (R-029)
- `echarts` imported fully rather than tree-shaken per-chart.
- Data Lab fires **7 requests per visit** (6 of which other pages also fire) — no shared cache/SWR layer.
- `chartRegistry` caps 12 captures (B-034).

---

## 8. Proposed Frontend Architecture (for approval)

> Goal: one coherent premium SOC design system, no page-level redesigns, preserve all real analytics.

**8.1 Design tokens (extend, don't replace)**
- Load **Inter** (self-hosted woff2 in `frontend/public/fonts` — no CDN dependency) + a mono for SQL (JetBrains Mono or keep `ui-monospace`).
- Define the type scale as Tailwind utilities: `text-2xl/20` display, `text-lg/28` page title, `text-sm/20` body, `text-xs/16` label, `text-[11px]` caption — **kill `text-[9px]`**.
- Give StatCard tones **6 real colors** (sage, gold, rose, cyan `#6BC7D8`, violet `#9C8AE0`, blue `#6B9BD8`) — all contrast-checked on `card #202820`.
- Standardize spacing: page = `space-y-6`, section = `space-y-4`, card grid = `gap-4`, card padding = `p-5`.
- Add a shared `TableHeader` cell component so header typography stops being hand-rolled.

**8.2 State layer**
- Upgrade `useApiData` → `useResource` with `data`, `loading` (no data yet), `refreshing` (data present), `error`; **never unmount on refetch** (fixes B-010).
- Create `<Section>` wrapper: `loading → skeleton`, `error → inline retry`, `empty → EmptyState`, `ready → children`. Every table/chart adopts it (fixes B-007/B-008-class issues).
- Per-tab error boundaries on Data Lab; per-section error card on BigData (fixes B-008/B-009).

**8.3 Navigation & routing**
- Add `NotFound` route; convert remaining `<a href>` to `Link`; lazy-load all routes (`React.lazy` + `Suspense` with skeleton) → fixes the 2 MB first paint (R-029) and gives natural per-page loading states.

**8.4 Charts & graph**
- Wrap ECharts in a `<Chart>` component that handles loading/empty/error + consistent height.
- Fix NetworkGraph legend to match actual Cytoscape style rules (single source of truth: build legend from the same style array).
- Add graph payload progress indicator (stream or staged message for the 2 MB fetch).

**8.5 Controls honesty**
- Wire ML selects to `POST /api/classification/run` & `/api/regression/run` (endpoints exist) or remove them (B-006).
- Add PDF download via existing `/api/reports/file` (B-005).
- Chart capture: show captured-vs-expected checklist instead of silent cap (B-034).

**8.6 Guardrails**
- No mock data, no fabricated zeros (missing → `—`), no removal of the honest generalization displays.
- Keep `frontend\src\lib\api.js` as the single API entry point; add the missing functions there rather than inline fetches.
- Add ESLint (`eslint-plugin-react-hooks`) + a Playwright smoke test hitting all 10 routes (currently zero frontend tests, R-028).

**Implementation order** is in `IMPLEMENTATION_ROADMAP.md` Phase 3.
