# VMI ProTrack — Post-Deployment & Go-Live Verification Checklist

Run this checklist immediately after publishing `VMI-ProTrack-Production` to HTTPS (Vercel).

## 1. Security & Environment Isolation
- [ ] URL uses **HTTPS** with valid TLS certificate.
- [ ] App is built with `APP_ENV=prod` (`scripts/build_prod_web.ps1`).
- [ ] Zero `DEMO` login buttons, zero `Reset Demo Data` actions, zero dev banner visible.
- [ ] Browser DevTools network tab confirms requests go **only** to `VMI-ProTrack-Production` (NOT `dikiomwndbkwborrxtum`).
- [ ] Direct refresh on deep routes (`/management`, `/employee`) serves the SPA cleanly (no HTTP 404).

## 2. Clean Baseline Counts
- [ ] Business Units: **5 total, 1 active** (`Machining Business Unit`).
- [ ] Roles: **6** (`plant_head`, `operational_head`, `production_supervisor`, `quality_supervisor`, `in_process_inspection`, `employee`).
- [ ] Management Users: **1 active Master Admin** (no dev/test accounts).
- [ ] Operational rows: **0** jobs, **0** batches, **0** inspections, **₹0.00** financial totals.
- [ ] Empty dashboard states render cleanly across all views without NaN, null, or red error banners.

## 3. Core Workflow Acceptance (After Importing Real Masters)
- [ ] Authorized tablet accepts 4-digit Employee PIN login; unauthorized browser is blocked.
- [ ] Start Production shows **individual production only** (zero Group toggle).
- [ ] Single active Business Unit auto-selects; searchable dropdowns show only valid mapped Part → Operation → Machine combinations.
- [ ] In-tolerance FPI allows immediate production start; mandatory NG blocks production.
- [ ] In-Process Inspector receives real-time notification & sound chime on FPI submission.
- [ ] Supervisor approval verifies qty, enters rejection/rework, and calculates `verified_qty × rate` (zero rejection deduction, zero rework pay).
- [ ] Employee, Operational Head, Plant Head, Earnings Ledger, Monthly Closing, and Excel/PDF exports show **identical INR totals**.
- [ ] `Download Master Template` produces **7 visible sheets** (`Employees`, `Machines`, `Parts`, `Operations_Rates`, `FPI`, `Management_Users`, `Rejection_Reasons`) with 5,000-row dropdown validation and zero demo entries.
- [ ] Offline disconnection preserves session/pending action gracefully and recovers cleanly when online.

## 4. Indicative Hosting & Infrastructure Costs (Owner Reference Only)
- **Supabase:** Free tier available for initial pilot (`500 MB` DB, `1 GB` storage); **Pro tier** (approx. **\$25/month** USD) recommended for daily production (no pausing, automated daily backups, higher limits).
- **Vercel:** Hobby tier free for non-commercial testing; **Pro tier** (approx. **\$20/seat/month** USD) recommended for commercial company deployment & SLA.
- **Custom Domain (optional):** Approx. **\$10–15/year** (e.g., `protrack.vmipl.com`).
- **Google Sheets Integration:** Deferred — no extra cost or credentials required now.
- **Android APK:** Deferred — same Flutter codebase reusable later.

*No paid services have been enabled or purchased by the assistant.*
