# VMIPL ProTrack — Project Requirements (Approved Source of Truth)

**Company:** Vijaya Manohar Industries Pvt. Ltd.  
**Application:** VMIPL ProTrack  
**Project Type:** Industrial Production, Quality Inspection and Piece Rate Earnings Management System  
**Document Status:** Baseline v1.0 (Stage 0)  
**Timezone:** `Asia/Kolkata` (IST, UTC+05:30)  
**Currency:** Indian Rupees (INR / ₹), Indian number formatting (`en_IN`)  
**Date / Time Format:** `DD/MM/YYYY`, `12-hour AM/PM`

---

## 1. Strategic Priorities (Ranked)

1. Accuracy of production records.
2. Accuracy of employee earnings.
3. Simplicity for shop-floor workers.
4. Data integrity.
5. Quality inspection traceability.
6. Reliable offline operation.
7. Prevention of duplicate payments.
8. Role-based access control.
9. Fast application performance.
10. Easy maintenance and future expansion.

---

## 2. Company & Business Unit Structure

Exact display names (never rename or abbreviate):

| # | Display Name | Internal ID Pattern | Phase 1 Status |
|---|---|---|---|
| 1 | Cutting Business Unit | UUID (independent of name) | Inactive |
| 2 | Fabrication Business Unit | UUID (independent of name) | Inactive |
| 3 | Bending Business Unit | UUID (independent of name) | Inactive |
| 4 | Powder Business Unit | UUID (independent of name) | Inactive |
| 5 | Machining Business Unit | UUID (independent of name) | **Active** |

- Preserve any company-supplied Excel BU codes verbatim.
- All 5 BUs are supported in code, schema, and admin UI from day one.
- Plant Head can activate/deactivate BUs through audited settings.
- Inactive BUs remain in admin/settings, retain master data and historical records, support historical reporting, are hidden from normal employee production selection, and are blocked from starting new jobs.
- BU deactivation handles existing open jobs through a controlled closure process.
- Core application logic must never hardcode machining-only rules.

---

## 3. Phase 1 Scope

### Included
- Employee management & Contractor management
- Business unit management
- Customer, Part, Machine, Operation & Part-wise Operation mapping
- Piece-rate management (effective-dated, `PER NOS` only)
- Group production management (manager-controlled % distribution totalling 100%)
- Production recording (single & simultaneous multi-machine jobs)
- Machine setup management (New Setup vs Continue Existing Setup)
- First Piece Inspection (FPI) dynamic templates & observations
- Quality Supervisor approval workflow & Quality Holds
- Production Supervisor approval workflow & correction returns
- Piece-rate earnings calculation (paise-precision integer/NUMERIC arithmetic)
- Individual earnings history & Monthly earnings register
- Flexible Excel master import wizard (XLSX/CSV)
- Excel & PDF reports (27 specified reports, including HR reconciliation export)
- Management dashboards (Plant Head, Operational Head, Production Supervisor, Quality Supervisor)
- Online/offline queue architecture & conflict handling
- Registered company tablet management
- Immutable audit logs
- Multilingual interface (English, Hindi, Marathi)

### Explicitly Excluded (Phase 1)
- Attendance calculation, biometric attendance, punch-in/out (managed in PagarBook)
- Leave management, overtime calculation, minimum wage calculation
- Salary advances, PF, ESIC, Professional Tax, salary deductions
- Full payroll processing & salary disbursement
- Contractor service charge calculation
- Inventory management & WIP material tracking
- ERP integration & unverified PagarBook API integration

> Piece-rate earnings must **never** be labelled as final net salary.

---

## 4. Key Functional Requirements Summary

### 4.1 Authentication & Device Control
- **Two portals:** Employee Tablet Portal and Management Portal.
- **Employees:** Login via employee code + 4-digit PIN (large numeric keypad). No email or phone required. PIN hashed server-side; attempt limits, lockout, audited resets. No directory enumeration.
- **Devices:** Company-registered tablets only (device enrollment, authorization status, revocation, heartbeat/last sync). Backend-enforced in production. Browser-based limitations must be documented.
- **Kiosk behavior:** Full-screen friendly, auto-logout after configurable inactivity (default 60s) with warning and draft protection. Active production jobs stay running after logout. Private UI state cleared on logout.
- **Management:** Individual email/username + password, password recovery, session expiry, MFA support for privileged roles. No service-role keys in client.

### 4.2 Production, Setup, FPI & Quality
- Shift schedule: **Day Shift** `08:00 AM – 08:00 PM`, **Night Shift** `08:00 PM – 08:00 AM` next day (12h, IST). Operational date = shift start date.
- Multiple simultaneous machines per employee allowed; conflicting ownership on the same machine+setup blocked (unless valid group/shared config).
- Automatic internal Job IDs — no manual job card, work order, batch, lot, customer, employee, or rate entry.
- FPI required on every new setup, new part, changed operation/fixture/setting, new drawing revision, or quality reinspection request. NOT required solely on employee or shift change when continuing an unchanged approved setup.
- Dynamic FPI templates supporting Numeric, OK/NG, Yes/No, Visual, Text, Reference Photo. Never prefill actuals with nominal values or auto-mark uninspected items OK.
- Production continues while FPI is pending (if submitted measurements pass), but final earnings confirmation requires both valid Quality Clearance and Production Supervisor approval. NG measurements trigger immediate Quality Hold.

### 4.3 Critical Earnings & Group Rules
- Payment unit: `PER NOS ONLY`, same rate for all employees on a BU+Part+Operation+EffectiveDate.
- Earnings = `Total Original Production Qty × Applicable Rate` (includes rejected quantities).
- Rework tracked separately; additional rework earnings = `0 INR`.
- Accepted Qty = `Total Processed Qty − Rejection Qty − Rework Qty` (mutually exclusive).
- Rejection + Rework ≤ Total Processed Qty.
- Group shares sum to **exactly 100%**. Snapshot captured at job start. Deterministic paise distribution guarantees shares sum exactly to total group earnings.
- Never multiply physical production quantity by group member count in reports.
- Financial states separated (never double-counted): Estimated, Pending Approval, Quality Hold, Approved, Adjustments, Period-Locked.
- Server-side authoritative calculation only; never trust client-submitted money values.

### 4.4 Offline-First & Synchronization
- Registered tablets support offline auth (time-limited), cached masters, starting/continuing jobs, FPI entry, quantity submission, viewing synced earnings and local pending queue.
- Persistent sync queue with globally unique idempotency key, device ID, employee ID, local timestamp, server sync watermark, master revision refs, retry count, and status (`Saved Locally`, `Pending Synchronization`, `Synchronizing`, `Synchronized`, `Conflict`, `Failed`).
- Connection indicator: Green (Online), Orange (Offline), Blue (Synchronizing), Red (Sync Attention Required).
- Offline quality submission is never treated as approved. Retries never duplicate earnings.

### 4.5 Reports & HR Export (27 Reports)
All 27 reports listed in Section 26 of the project specification must support search, filter, date range, BU, sorting, pagination, Excel/PDF export (formula-injection safe), and print-friendly layout. HR Export strictly separates approved piece-rate earnings from pending amounts.

### 4.6 Monthly Earnings Closing
Pre-close checklist verifies pending quality approvals, pending supervisor approvals, unresolved corrections, quality holds, unsynchronized devices, and incomplete jobs. Reopening requires Plant Head authorization, reason, and audit log entry.

### 4.7 Localization
English, Hindi, and Marathi across all UI labels, dialogs, validations, errors, and statuses. Never translate codes, part numbers, employee codes, machine IDs, engineering dimensions, or drawing references. Switch languages dynamically without app restart.

---

## 5. Stage 1.2 Updated & Frozen Phase 1 Requirements (22/12/2026)
- **Batch-Based FPI Mandate:** First Piece Inspection (FPI) is mandatory for **EVERY NEW PRODUCTION BATCH**, even when machine setup remains unchanged. Approved FPI from an earlier batch may never be reused for a new batch.
- **Setup Requalification:** Setup changes requiring requalification continue to require fresh FPI.
- **Batch Continuation & Closure:** Operator or shift change alone preserves an approved batch FPI. Unresolved Quality Hold blocks starting a replacement batch against the same setup. Batch closure (`Batch Continues` vs `Batch Finished`) is blocked if other active jobs depend on it.
- **No Photography (Phase 1):** Zero employee photo, component photo, or inspection photo capture/upload requirements. Engineering drawings and SOP reference PDFs remain permitted.
- **No Production Targets:** Zero hourly targets, zero employee target-vs-actual comparisons, zero mandatory intermediate running quantity updates. Quantities are recorded at job completion or shift end.
- **No WIP / No Manual Batch Entry:** Automatic internal UUIDv4 batch ID + display tag (`B-YYYYMMDD-NNNN`). No manual job card or batch number entry.
- **Attendance & Payroll Excluded:** PagarBook and HR handle attendance and payroll independently; VMIPL ProTrack calculates piece-rate earnings only.

---

## 6. Change Control
Do not silently remove or modify approved requirements. Record any approved scope changes in `CHANGELOG.md` and update this document with date and rationale.
