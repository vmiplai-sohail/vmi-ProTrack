# VMI ProTrack — Known Limitations & Production Readiness Checklist

## Known Limitations
1. **Google Sheets Live Sync:** Code and settings screen are present in disabled state; live Google credentials remain deferred until separately authorized.
2. **Android APK:** Deferred; same Flutter codebase supports future Android compilation (`camera`/`keystore` plugins will replace WebRTC/`localStorage`).
3. **Legacy `.tif` Drawings:** Web browsers cannot render TIFF images natively; convert any `.tif` files from the backup archive to **PDF or PNG** before re-uploading.
4. **Live Camera Hardware:** WebRTC camera capture works on HTTPS origins (including `https://vmi-protrack.pages.dev`) when camera permission is granted; automated headless Chromium cannot test a physical webcam lens.
5. **Backup Exports vs DB Backups:** In-app JSON/Excel downloads inside **Settings → Backup & Data Management** are readable data exports (excluding credentials/PINs). Full PostgreSQL point-in-time backups require Supabase Dashboard backups.
6. **Clean-DB E2E Writes:** Full multi-user live write-through transactions (FPI→hold→complete→correct) were intentionally **not** inserted into the cleaned production database so zero test rows pollute real production data.

## Readiness Assessment (Honest Evidence-Based Status)
| Readiness Level | Status | Notes |
| --- | --- | --- |
| **READY FOR ACTUAL MASTER DATA IMPORT** | **YES** | Clean DB (`5 BUs / 1 active / 6 roles / 1 Master Admin / ₹0.00`), 7-sheet template ready (`VMI_ProTrack_Final_Master_Template.xlsx`, 5,000-row validation, optional BU, multi-machine CSV). |
| **READY FOR CONTROLLED SHOP-FLOOR TRIAL** | **YES (after real master import + tablet enrollment)** | Machine row-level locking, emergency release, maintenance toggle, photo capture/upload, shift editing, `All Plant Locations` QC/Inspector access, and password recovery are all deployed and verified. |
| **READY FOR FULL PRODUCTION USAGE** | **RECOMMENDED AFTER 1–2 WEEK PILOT** | Validate physical webcam capture on actual shop-floor tablets, enroll every tablet, verify shift timings, and enable Supabase automated daily backups if required (no paid upgrades enabled). |
