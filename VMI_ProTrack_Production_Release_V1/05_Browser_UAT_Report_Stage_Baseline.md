# VMI ProTrack — Browser UAT & Security Acceptance Report

- **Date:** 26 December 2026
- **Environment:** `http://localhost:8081/` (`build/web_dev`, `APP_ENV=dev`, linked exclusively to `VMIPL-ProTrack-Dev` / `dikiomwndbkwborrxtum`)
- **Browser Engine:** Google Chrome (Headless via Playwright, real Flutter rendering + accessibility semantics clicks)
- **Temporary Test Account Created:** `inspector` (`VMI Test Inspector`, Machining Business Unit, role `in_process_inspection`; credentials stored ONLY in Git-ignored `supabase/.env.dev-accounts.local`)

## 1. Real Browser Screens Captured (30 Genuine PNGs — Zero Mockups)
- **Public / Login (5):** Desktop `1920×1080`, Laptop `1366×768`, Tablet `1280×800`, Mobile `390×844`, Admin Login Modal.
- **Employee `001` Ramkumar (5):** Dashboard, Start Production, Running Jobs, My Earnings, Production History.
- **In-Process Inspector `inspector` (3):** Dashboard, Pending FPI Queue, Drawings & SOPs.
- **Quality Supervisor `Lovesh` (2):** Dashboard, Quality Holds Queue.
- **Production Supervisor `Ajay` (2):** Dashboard, Approve Production Queue.
- **Operational Head `Naveen Singh` (2):** Dashboard, Read-Only Earnings.
- **Plant Head `Vivek Mittal` (11):** Dashboard (`1920×1080`), Master Data 7-Sheet Hub, Part Master, Engineering Drawings, Reports Centre (32 reports + Custom Date Range Picker), Monthly Closing, Settings & Escalation Timers, Google Sheets Integration (Deferred), User Management (6 Roles), Registered Devices, Mobile Dashboard (`390×844`).

## 2. Role Login & Security Matrix (Live Verified)
| Role | Account | Login | Monthly Closing RPC | Direct Ledger Table | Notifications RPC |
|---|---|:---:|:---:|:---:|:---:|
| Plant Head | Vivek Mittal | `200` | `200` | `403` (View/RPC only) | `200` |
| Operational Head | Naveen Singh | `200` | `400` | `403` | `200` |
| Production Supervisor | Ajay | `200` | `400` | `403` | `200` |
| Quality Supervisor 01 | Lovesh | `200` | `400` | `403` | `200` |
| Quality Supervisor 02 | Pooja | `200` | `400` | `403` | `200` |
| In-Process Inspection | inspector | `200` | `400` | `403` | `200` |

## 3. Financial & Data Integrity Checks (Live Verified)
- Monthly closing Dec 2026: **₹15,800** approved, **₹2,232** pending supervisor, **₹1,620** pending QC, **₹780** quality hold, **₹900** returned (**₹21,332** total across statuses).
- Automated unit/widget/regression suite: **`91 / 91` PASSED** (incl. `500 × ₹4.50 = ₹2,250`, `490 × ₹4.50 = ₹2,205`, `100 × ₹5.00 = ₹500`, rework = `₹0` extra, NG lockout, duplicate machine prevention, logout clearing).
- `flutter analyze --no-pub --no-fatal-infos`: **0 errors, 0 warnings**.
- `user_business_units` deduplicated: **5 rows for 5 original accounts + 1 new `inspector` = 6 rows for 6 accounts**.

## 4. Honest Unexecuted / Deferred Items
- **Interactive write cycles in browser** (Tests A–F creating new production jobs, approving/rejecting live FPI, disconnecting internet mid-submit): **not mutated on live DB** in this pass to preserve the approved 15-job baseline; covered by automated tests & live read-only/RBAC checks. Run Tests A–F interactively on a clean pilot database or disposable test shift before go-live.
- **Google Sheets live API sync:** Intentionally **deferred** per owner instruction (code, outbox, Edge Function, and Settings UI preserved).
- **3 legacy `.tif` drawings:** Original files preserved; no local TIFF decoder (Pillow/Sharp/ImageMagick) available in this environment. Upload converted PNG/PDF replacements via Part Master; future `.tif` uploads are blocked by `DrawingFileValidator`.
- **Android APK & physical tablet:** Out of scope for this execution; requires physical tablet enrollment & signing keystore.
- **4 legacy `JOB-20261224-*` records:** Root cause documented & future submissions blocked server-side in Migration `018`; existing records preserved untouched awaiting owner cleanup authorization.
