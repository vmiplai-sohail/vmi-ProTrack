# VMIPL ProTrack — Core Business Rules Specification

All rules below are implemented as pure deterministic domain functions in `lib/domain/rules/business_rules.dart` and mirrored in PostgreSQL RPCs (Stage 2).

---

## 1. Piece-Rate Earnings Rule (Critical)
- **Payment Unit:** `PER NOS ONLY` (no hourly/shift/employee-specific overrides in Phase 1).
- **Basis:** Total **original** processed quantity, **including rejected quantities**.
- **Formula (Individual):**
  `earnings_paise = total_original_qty * rate_per_piece_paise`
- **Rework Rule:** Rework is tracked separately; additional rework piece-rate earnings = **0 INR**.
- **Accepted Quantity:**
  `accepted_qty = total_processed_qty - rejected_qty - rework_qty`
- **Validation:** All quantities are whole non-negative integers; `rejected_qty + rework_qty <= total_processed_qty`.
- **Precision:** Use integer **paise** (`1 INR = 100 paise`) in Dart and `NUMERIC(14,2)` in PostgreSQL. Never use binary floating-point arithmetic for monetary totals.

---

## 2. Group Production Distribution Rule
- Manager-maintained group revisions must have member percentages totalling **exactly 100.00%** (10000 basis points).
  - Reject 95% or 105% or any sum ≠ 100.00%.
  - Reject duplicate employees inside the same group revision.
- Physical production quantity is recorded **once per group job** — never multiplied by member count in reports.
- **Deterministic Paise Distribution (Largest Remainder Method):**
  1. Compute exact shares in paise numerator: `raw_i = total_paise * bps_i` (where `bps_i = pct * 100`, sum = `10000`).
  2. Base share: `floor_i = raw_i ~/ 10000`.
  3. Remainder: `rem_i = raw_i % 10000`.
  4. Leftover paise: `leftover = total_paise - sum(floor_i)`.
  5. Sort indices by `rem_i DESC`, tie-break deterministically by `employee_code ASC` (or index).
  6. Distribute `+1 paisa` to the top `leftover` members.
  7. Result: `sum(shares) == total_paise` **always**.

---

## 3. Shift & Operational Date Rules (`Asia/Kolkata`)
- **Day Shift:** `08:00 AM` to `08:00 PM` IST (12 hours). Operational date = calendar date of shift start.
- **Night Shift:** `08:00 PM` to `08:00 AM` next day IST (12 hours). Operational date = **shift start date**.
  - Example: `22/12/2026 08:00 PM` to `23/12/2026 08:00 AM` → Shift Date is `22/12/2026` (Night Shift).
  - Job entry at `23/12/2026 02:15 AM` belongs to Night Shift of `22/12/2026`.
- Production continuing across shifts uses a controlled handover without duplicating quantity.
- Attendance must **never** be derived from production login/logout or job durations.

---

## 4. Production Batch, Machine Setup & FPI Rules (Updated Stage 1.2)
- **Every New Production Batch Requires Fresh FPI:** Even if the machine setup, part, and operation remain unchanged, starting a **New Batch** always generates a globally unique internal UUIDv4 `batch_id` + display number (`B-YYYYMMDD-NNNN`) and mandates a fresh FPI (`not_submitted`).
- **Previous Batch Approval Isolation:** An approved FPI from an earlier batch can **never** approve a new batch.
- **New FPI Also Required when:** setup change, different part, changed operation, fixture change, engineering drawing revision change, or quality reinspection requested.
- **New FPI NOT Required when:** continuing an **existing compatible approved batch** across an employee change or shift change with unchanged setup and specs.
- **Quality Hold Anti-Bypass:** Starting a replacement batch against a setup with an unresolved Quality Hold is blocked.
- **Batch Closure Guard:** Completing a job offers `Batch Continues` vs `Batch Finished`. Closing a batch is blocked while another active job still depends on it.
- **Strict FPI Approval Safeguard:** Any mandatory **NG** observation (e.g., `55.26 mm` vs max `55.20 mm`), incomplete mandatory observation, missing batch/setup/template reference, or already-decided attempt strictly **disables and rejects** normal approval (`BusinessRules.validateFpiApproval`).
- **Approved FPI Immutability:** Approved inspections are read-only; reinspection creates a linked new attempt preserving all prior observations.
- **Tolerance Check (Inclusive default):**
  - `min_acceptable = nominal + lower_tolerance`, `max_acceptable = nominal + upper_tolerance`.
  - Exact boundary (`actual == min` or `actual == max`) → **OK**.
  - Outside `[min, max]` → **NG** (triggers Quality Hold on affected setup and batch).
- Actual values are never prefilled with nominal values; uninspected items are never auto-marked OK.

---

## 5. Earnings Finalization Gate
An `earnings_transaction` can transition to **Approved** ONLY when ALL five conditions hold:
1. Production quantity is approved by an authorized Production Supervisor.
2. Applicable FPI / quality inspection is approved.
3. No unresolved Quality Hold exists on the setup or job.
4. Applicable piece-rate revision snapshot and group distribution (if group) are valid.
5. No unresolved synchronization conflict exists (and the earning period is open).

Neither Supervisor approval alone nor Quality approval alone may finalize earnings.

---

## 6. Financial State Separation (Zero Double Counting)
Each job/member earning resides in **exactly one** active state at a time:
- `Estimated` (active/in-progress preview)
- `Pending Approval` (submitted, awaiting Supervisor and/or Quality)
- `Quality Hold` (NG or rejected FPI awaiting disposition)
- `Approved` (cleared by both Production Supervisor and Quality)
- `Period-Locked` (inside a closed monthly period)
- Adjustments are separate immutable delta records (`earnings_adjustments`).

---

## 7. Snapshotting & Immutability
- Rate revision is snapshotted at job start — future rate changes never recalculate past earnings.
- Group membership & percentages are snapshotted at job creation — future group changes never alter past shares.
- Inspection template & parameter specs are snapshotted per inspection report.
- Approved financial history cannot be deleted; corrections use reversing/adjustment records.
- Closed earning periods reject edits and rate changes; reopening requires Plant Head reason + audit log.

---

## 8. Machine-Level Ownership & Financial Parity Rules (Added Stage 1.3)
- **One Machine, One Active Authoritative Job:** One employee may operate multiple *different* machines simultaneously, but conflicting active individual/group jobs on the *same* machine are strictly blocked with `"Production is already active on this machine."`.
- **Unique Active Worker Counting:** Group jobs count every individual member employee ID (never 1 for a group).
- **Consistent Financial Categories:** Pending Approval (`₹3,850.00`), Quality Hold (`₹780.00`), Combined Pending + Hold (`₹4,630.00`), and Returned for Correction (`₹900.00`) are labelled identically across Plant Head and Operational Head dashboards from `EarningsAggregationService`.
