# VMI ProTrack — Financial Reconciliation Report (₹14,300 Discrepancy Resolution)

**Company:** Vijaya Manohar Industries Pvt. Ltd.  
**Environment Audited:** `VMIPL-ProTrack-Dev` (`dikiomwndbkwborrxtum`, region `ap-south-1`)  
**Date:** 2026-12-27  
**Authoritative Ledger Check:** `fn_get_monthly_closing_summary(2026, 12)` & `fn_get_earnings_ledger()`

## 1. Issue Identified

Previous management screenshots showed a **₹14,300.00** inflation in pending earnings compared to the authoritative PostgreSQL earnings ledger:

| Financial Category | Authoritative DB Ledger | Previous UI Screenshot | Variance |
| --- | ---: | ---: | ---: |
| Approved Earnings | ₹15,800.00 | ₹15,800.00 | ₹0.00 |
| Pending Supervisor Approval | ₹2,232.00 | ₹16,532.00 | +₹14,300.00 |
| Pending Quality Approval | ₹1,620.00 | ₹1,620.00 | ₹0.00 |
| Combined Pending (Sup + QC) | ₹3,852.00 | ₹18,152.00 | +₹14,300.00 |
| Quality Hold | ₹780.00 | ₹780.00 | ₹0.00 |
| Returned for Correction | ₹900.00 | ₹900.00 | ₹0.00 |
| Ramkumar (001) Pending | ₹1,125.00 | ₹15,425.00 | +₹14,300.00 |

## 2. Exact Root Cause (Verified via Live Read-Only Queries)

Five legacy `submitted` jobs existed in `production_jobs` with **NO** corresponding row in `earnings_transactions` (`is_pending_supervisor_approval = false` AND `is_pending_quality_approval = false`):

| Job Code | Employee | Qty | Rate (INR) | Estimated Amount (INR) | FPI Status | Ledger Posted? |
| --- | --- | ---: | ---: | ---: | --- | --- |
| `JOB-20261224-3ed653` | 001 (Ramkumar) | 600 | ₹5.25 | ₹3,150.00 | `not_submitted` | No |
| `JOB-20261224-4893d2` | 001 (Ramkumar) | 200 | ₹7.75 | ₹1,550.00 | `not_submitted` | No |
| `JOB-20261224-abc006` | 001 (Ramkumar) | 700 | ₹4.50 | ₹3,150.00 | `not_submitted` | No |
| `JOB-20261224-0978b0` | 001 (Ramkumar) | 500 | ₹12.00 | ₹6,000.00 | `not_submitted` | No |
| `DEMO-JOB-008` | 001 (Ramkumar) | 100 | ₹4.50 | ₹450.00 | `approved` | No |
| **Total Variance** | | | | **₹14,300.00** | | |

### Code-Level Defect
In `lib/data/live/live_sync_service.dart`, jobs without an `earnings_transactions` row received `earningsStateOverride: null`. Consequently, `ProductionJob.earningsState` (`lib/domain/entities/entities.dart`) fell back to `EarningsState.pendingProductionApproval` / `EarningsState.pendingBothApprovals` for every job with `status == JobStatus.submitted`. `EarningsAggregationService.summarize` then added the **₹14,300.00** of unposted submissions into **Pending Approval** across Employee, Operational Head, Plant Head, and Report screens.

## 3. Permanent Fix Implemented

1. Added **`EarningsState.unpostedSubmission`** (`isPending == false`) in `lib/domain/entities/entities.dart`.
2. Updated `lib/domain/services/earnings_aggregation_service.dart` to track unposted submissions separately in `unpostedEstimatePaise` / `unpostedCount`, **strictly excluded** from `approvedEarningsPaise`, `pendingEarningsPaise`, `qualityHoldEarningsPaise`, `returnedEarningsPaise`, and `combinedPendingAndHoldPaise`.
3. Updated `lib/data/live/live_sync_service.dart` so live employee and management jobs with `status == submitted` and NO ledger row / pending queue flag are classified strictly as `EarningsState.unpostedSubmission`.
4. Updated `lib/features/employee/employee_dashboard_screen.dart` to display unposted submissions with a neutral badge (never orange "Pending").
5. Updated `lib/features/reports/report_engine.dart` (`fin_reconciliation`) to show **Unposted Submissions (Excluded)** on a separate informational line when present.
6. Added regression test `test/final_release_reconciliation_and_excel_test.dart` reproducing all 5 exact transactions (`₹15,800 / ₹3,852 / ₹1,125 / ₹780 / ₹900 / ₹14,300 excluded`).
