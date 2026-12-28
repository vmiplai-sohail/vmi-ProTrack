# VMIPL ProTrack — UI & UX Design System

**Style:** Minimalist, crisp industrial enterprise manufacturing UI.  
**Design Framework:** Material 3 (`useMaterial3: true`), zero glassmorphism, minimal flat shadows, subtle `1px` borders, clear hierarchy.

---

## 1. Colour Palette

| Token | Hex | Usage |
|---|---|---|
| Primary Navy | `#142B49` | Brand headers, navigation rail, primary emphasis, logo lockup |
| Secondary Blue | `#2563EB` | Interactive actions, links, active tabs, synchronizing status |
| Success Green | `#16A34A` | Approved, OK tolerance, Online connection |
| Warning Orange | `#F59E0B` | Pending, Quality Hold warnings, Offline connection |
| Error Red | `#DC2626` | Rejected, NG tolerance, Sync conflict/error, revocations |
| App Background | `#F5F7FA` | Canvas backdrop |
| Card Background | `#FFFFFF` | Cards, panels, tables, sheets |
| Surface Border | `#E2E8F0` | Hairline dividers and card outlines |
| Primary Text | `#172033` | Headings, numeric values, body text |
| Secondary Text | `#64748B` | Labels, metadata, helper captions |

Status must **never** be conveyed by colour alone — always pair an icon + short text label.

---

## 2. Typography & Scripts
- Clean sans-serif hierarchy supporting **English** and **Devanagari** (Hindi / Marathi).
- Tabular figures (`FontFeature.tabularFigures()`) on all INR earnings, quantities, tolerances, times, and KPI values so columns align crisply.
- Stage 10 will verify bundled `Noto Sans` + `Noto Sans Devanagari` `.ttf` assets for guaranteed offline Devanagari rendering.

---

## 3. Dual-Experience Layout Rules

### Employee Tablet Portal (Shop Floor)
- Touch targets: minimum `48dp`; primary production actions `56–64dp`.
- Large numeric keypad (`60dp+` buttons) for 4-digit PIN and production quantity entry.
- Prominent machine numbers, part numbers, piece rates, and status pills.
- Zero horizontal scrolling on ordinary forms; works smoothly in both portrait and landscape tablet viewports.
- Minimal navigation chrome, clear Back / Cancel / Confirm controls, persistent Connection & Language indicators.

### Management Portal (Desktop, Laptop, Tablet, Mobile)
- Collapsible left sidebar navigation (`NavigationDrawer` on mobile/narrow viewports, persistent slim/expanded rail on desktop).
- Compact top header with page title, active BU/environment badge (`DEMO`), connection status toggle (in demo), language switcher, and user menu.
- Responsive KPI card grids (`LayoutBuilder` / `Wrap`), filter bars, scrollable data tables, clean dialogs, and visual charts.

---

## 4. Branding & Phase 1 Scope Rules (Updated Stage 1.2)
- Company Name: **Vijaya Manohar Industries Pvt. Ltd.**
- Application Name: **VMIPL ProTrack**
- Configurable company logo placeholder (geometric industrial monogram in Navy `#142B49`).
- Accurate financial terminology: always display **"Piece-Rate Earnings"**, never **"Net Salary"**.
- Zero photography UI, zero production target widgets, zero manual batch/job card entry.
- Body-level connection & simulated sync status banner (`ConnectionStatusBanner`) visible whenever offline/syncing/attention.
- Status-dependent FPI action buttons (`Start FPI`, `Continue FPI`, `View Submitted FPI`, `View Approved FPI`, `View Rejection & Reinspect`, `Perform Reinspection`, `View Quality Hold`).
