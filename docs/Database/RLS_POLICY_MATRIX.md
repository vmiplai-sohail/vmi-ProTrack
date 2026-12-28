# RLS_POLICY_MATRIX.md — VMIPL ProTrack

| Resource / View / RPC | `anon` | Employee (tablet JWT) | Quality Supervisor | Production Supervisor | Operational Head | Plant Head |
|---|---|---|---|---|---|---|
| `app_private.*` | DENY | DENY | DENY | DENY | DENY | DENY (Edge Fn only) |
| `business_units` | DENY | Own active BU | Assigned BUs | Assigned BUs | Active BUs (RO) | All BUs (RW via RPC) |
| `employees` | DENY | Own row only | Assigned BU | Assigned BU | Active BUs (RO) | All (RW) |
| `contractors` | DENY | DENY | DENY | DENY | Active (RO) | All (RW) |
| `piece_rates` / `_revisions` (direct) | DENY | DENY | DENY | DENY | Revoked (via view/RPC) | Revoked (via view/RPC) |
| `production_jobs` (direct) | DENY | DENY | DENY | DENY | DENY | DENY |
| `v_supervisor_production_jobs` (**0 financial cols**) | DENY | DENY | DENY | Assigned BU | Active BUs | All BUs |
| `v_quality_inspection_queue` (**0 financial cols**) | DENY | DENY | Assigned BU | DENY | Active BUs | All BUs |
| `v_employee_own_production` | DENY | Own jobs + group member | DENY | DENY | DENY | DENY |
| `v_employee_own_earnings` | DENY | Own rows only | DENY | DENY | DENY | DENY |
| `v_operational_financial_summary` | DENY | DENY | DENY | DENY | Active BUs (RO) | All BUs (RO) |
| `v_plant_head_dashboard` | DENY | DENY | DENY | DENY | DENY | All BUs |
| `audit_events` | DENY | DENY | DENY | DENY | DENY | Read-only (no U/D) |
| `fn_start_production_job` | DENY | Allowed (own BU, active) | DENY | DENY | DENY | DENY |
| `fn_save_or_submit_fpi` | DENY | Allowed (own BU) | DENY | DENY | DENY | DENY |
| `fn_decide_fpi` | DENY | DENY | **Allowed** (no NG!) | DENY | DENY | **DENY** (no bypass) |
| `fn_record_quality_disposition` / `fn_release_quality_hold` | DENY | DENY | **Allowed** | DENY | DENY | DENY |
| `fn_submit_production` / `fn_resubmit_production` | DENY | Allowed (own job) | DENY | DENY | DENY | DENY |
| `fn_decide_production` / `fn_return_production` | DENY | DENY | DENY | **Allowed** (no ₹ in reply!) | Allowed | Allowed |
| `fn_toggle_business_unit` | DENY | DENY | DENY | DENY | DENY | **Allowed** |
| `fn_close_earning_period` / `fn_reopen_earning_period` | DENY | DENY | DENY | DENY | DENY | **Allowed** |
| `fn_post_earnings_adjustment` | DENY | DENY | DENY | DENY | DENY | **Allowed** |

> **Key Guarantee:** Every single `SELECT` policy for `Production Supervisor` and `Quality Supervisor` omits financial tables, financial columns, and financial RPC response values.
