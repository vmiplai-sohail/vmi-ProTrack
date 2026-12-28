# VMI ProTrack — Backup, Recovery & Demo Cleanup Guide

## 1. Verified Pre-Cleanup Backup (Completed)

- **Archive Path (outside Git & public web root):**  
  `C:\Nexora Growth\APP Data\VMI_ProTrack_Backups\2026-12-27_pre_cleanup\`
- **Database Snapshot:** `vmi_dev_backup.json` (`470,744` bytes)
- **SHA-256 Checksum:** `26ac4a663fa7e4be11be68f07ff4be34ce5a4cd701119679f2acf052d2bc34f8`
- **Parse Verification:** Passed JSON parse & integrity check.
- **Inventory File:** `BACKUP_INVENTORY.json`
- **Drawing Files Backed Up:** `7 / 7` files in `drawings\` — including potentially genuine company drawings (`CNH_84373822_J_MP_02_E.PDF`, `4122372-001R0.tif`, `4225274-001R0.tif`).

### Backed-Up Baseline Counts (`VMIPL-ProTrack-Dev`)
- Business Units: **5** (`Machining Business Unit` active; 4 inactive)
- Employees: **75**
- Parts: **101**
- Production Jobs: **19**
- Audit Events: **259**
- Engineering Drawings: **7**

## 2. Controlled Cleanup Script

- **Script Path:** `supabase/scripts/cleanup_demo_data_for_production.sql`
- **Status:** Prepared & dry-run guarded (`ROLLBACK;` by default). **NOT executed automatically** on `VMIPL-ProTrack-Dev` because:
  1. No replacement company Master Admin credentials have been supplied yet — removing the current Plant Head (`Vivek Mittal`) would lock out administration.
  2. Potentially real company drawing files (`.tif` & PDF) exist in dev storage and must remain preserved until company sign-off.
  3. **Recommended Launch Path:** Create a brand-new dedicated production Supabase project (`VMI-ProTrack-Production`, Mumbai `ap-south-1`), run forward-only migrations `001..020`, seed only the 5 BUs / 6 roles / shifts / settings, and provision 1 verified Master Admin — resulting in a spotless DB with zero audit-trigger bypasses!

## 3. Restoration Procedure

1. Keep `vmi_dev_backup.json` and `drawings\` in restricted company storage (do NOT commit to Git).
2. To restore drawings, upload PDFs/PNGs/JPEGs from `drawings\` via **Master Data → Part Master → Drawing Upload** (convert legacy `.tif` drawings to PDF/PNG first so web browsers render them directly).
3. To inspect or replay historical dev records, verify SHA-256 first:
   ```powershell
   Get-FileHash "C:\Nexora Growth\APP Data\VMI_ProTrack_Backups\2026-12-27_pre_cleanup\vmi_dev_backup.json" -Algorithm SHA256
   ```
