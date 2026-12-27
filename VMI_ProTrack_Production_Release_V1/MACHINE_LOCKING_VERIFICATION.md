# VMI ProTrack — Machine Locking & Concurrency Verification

## Database-Level Protection
- **Partial Unique Index:** `uq_active_machine_job` on `public.production_jobs (machine_id) WHERE status IN ('active', 'on_hold')`
- **Row-Level Locking:** `fn_start_production_job` executes `SELECT * FROM public.machines WHERE id = p_machine_id FOR UPDATE;` before checking conflicts or inserting a new job.
- **Unique Violation Handling:** Catches PostgreSQL `unique_violation` (`23505`) and returns:  
  *"This machine has just been assigned to another operator. Please select another available machine."*
- **Idempotency:** `production_jobs.idempotency_key` (`UNIQUE`) prevents duplicate jobs from double-clicks or network retries.

## Machine Availability Matrix
| Condition | Available? | Enforced Where |
| --- | :---: | --- |
| Idle (`is_active=true`, no active/on_hold job, not maintenance) | **Yes** | `fn_get_machine_availability` & UI |
| Job confirmed / FPI pending / Running / Quality Hold | **No** | `uq_active_machine_job` + `StartProductionScreen` filter |
| Employee logged out / Browser closed | **No** | Persisted server-side in `production_jobs` |
| Under maintenance (`is_under_maintenance=true`) | **No** | `fn_start_production_job` + `fn_get_machine_availability` |
| Machine inactive (`is_active=false`) | **No** | `fn_start_production_job` + UI |
| Production closed & submitted to server (`status='submitted'`) | **Yes** | Released immediately before supervisor qty approval |
| Emergency release completed (`fn_emergency_release_machine`) | **Yes** | Refuses if active Quality Hold exists; mandatory audit reason |

## Multi-Machine & Multi-Operator Support
- One employee may run multiple **different** machines simultaneously (`CNC-01` + `CNC-02`).
- Multiple eligible machines mapped to one Part + Operation via comma-separated Excel (`CNC-01,CNC-02,CNC-03`) are locked **independently by physical `machine_id`**.
- **Emergency Machine Release** is restricted to **Master Admin** (`plant_head`) and **Production Supervisor** within assigned BU, requires a mandatory reason (≥ 5 characters), notifies the employee, records an audit event, and refuses to bypass active Quality Holds.
