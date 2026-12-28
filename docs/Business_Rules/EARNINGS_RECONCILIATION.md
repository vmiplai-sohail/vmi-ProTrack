# EARNINGS_RECONCILIATION.md — VMIPL ProTrack

> **Scope:** Piece-rate earnings **only**. Attendance, overtime, minimum wage, PF, ESIC, PT, advances, and net salary disbursement are handled externally by **PagarBook / HR**.

## 1. Numeric Precision & Rounding Policy

- Piece rates stored as `NUMERIC(14, 4)` (supports fractional rupee rates such as `₹4.5025` per piece).
- Final monetary ledger values stored as `NUMERIC(14, 2)` (exact paise; zero IEEE-754 floating-point types anywhere).
- Calculation inside `fn_decide_production`:
  ```sql
  v_gross_paise := ROUND(v_sub.total_qty::NUMERIC * v_job.rate_per_piece_snapshot * 100)::BIGINT;
  ```
- Payable quantity = `total_qty` (original production **including** rejected quantities).
- Additional rework earnings = `₹0.00` (enforced by database check constraint `CHECK (rework_amount = 0.00)`).

## 2. Verified Examples

| Scenario | Original Qty | Rejected | Rework | Accepted | Rate | Gross Earnings | Distribution |
|---|---:|---:|---:|---:|---:|---:|---|
| Individual (Stage 1.3) | `500` | `20` | `10` | `470` | `₹4.50` | `₹2,250.00` | Employee: `₹2,250.00` |
| Individual (Unit test) | `100` | `5` | `0` | `95` | `₹5.00` | `₹500.00` | Employee: `₹500.00` |
| Group 50 / 30 / 20% | `500` | `0` | `0` | `500` | `₹12.00` | `₹6,000.00` | A: `₹3,000.00`, B: `₹1,800.00`, C: `₹1,200.00` |
| Fractional Rounding (`₹10.00`) | — | — | — | — | — | `₹10.00` (1000 p) | `33.33% / 33.33% / 33.34%` → `333 / 333 / 334` p = `1000` p exact |

## 3. Largest-Remainder Group Allocation

`app_private.fn_calculate_group_shares_paise(p_gross_paise, p_job_id)`:
1. Uses frozen `production_job_members.percentage_bps_snapshot` (never current Group Master percentages).
2. Deferred constraint trigger `trg_group_members_sum` guarantees percentages sum to exactly `10000` bps (`100.00%`).
3. Computes integer `floor_paise = (gross * bps) / 10000` and remainder `(gross * bps) % 10000`.
4. Distributes residual paise deterministically by highest remainder, tie-broken by `employee_id ASC`.
5. Guarantees `SUM(employee_paise) === gross_paise` identically to the last paise.

## 4. Standardized Reporting States (Plant Head & Operational Head Parity)

Exposed via `public.v_operational_financial_summary`:
- `approved_amount` (`approved` + `period_locked`)
- `pending_approval_amount` (`pending_quality_approval` + `pending_production_approval` + `pending_both_approvals`)
- `quality_hold_amount` (`quality_hold`)
- `combined_pending_and_hold_amount` (`pending_approval_amount + quality_hold_amount`)
- `returned_amount` & `returned_count` (`returned_for_correction` — kept separate!)
- `adjusted_amount` (`adjusted` + delta rows in `earnings_adjustments`)

## 5. Immutability & Duplicate Prevention

- `UNIQUE (submission_id, employee_id)` + `idempotency_key UNIQUE` prevent double posting.
- Closing a month via `fn_close_earning_period` requires zero pending/hold/returned rows, sets rows to `period_locked`, and activates trigger `fn_block_closed_period_earnings()`.
- Post-close corrections require a new delta row in `earnings_adjustments` (Plant Head only, reason mandatory, audited).
