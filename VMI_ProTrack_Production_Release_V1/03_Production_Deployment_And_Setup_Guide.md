# VMI ProTrack — Production Deployment, Master Admin & Tablet Setup Guide

## 1. Current Infrastructure Status

- **Authorized Dev Project:** `VMIPL-ProTrack-Dev` (`dikiomwndbkwborrxtum`, region `ap-south-1`) — migrations `001`–`020` applied, 6 Edge Functions deployed.
- **Unrelated Project (`Ai Assistant`):** Untouched.
- **Production Project (`VMI-ProTrack-Production`):** **Owner action required** (creating a separate production Supabase project requires owner organization approval/billing selection).
- **Web Hosting (Vercel):** **Owner action required** (Vercel CLI is not installed/authenticated on this workstation). Ready-to-deploy `vercel.json` and `scripts/build_prod_web.ps1` are prepared in the repo.

## 2. Step-by-Step Production Go-Live

### Step A — Create Clean Production Backend (`VMI-ProTrack-Production`)
1. In the Supabase Dashboard, create a new project named **`VMI-ProTrack-Production`** in region **South Asia (Mumbai) `ap-south-1`**.
2. Link and push the existing forward-only migrations (`001`–`020`):
   ```powershell
   npx.cmd supabase link --project-ref <PROD_REF>
   npx.cmd supabase db push --remote
   ```
3. Deploy the 6 Edge Functions:
   - `employee-pin-auth`
   - `device-enroll`
   - `admin-reset-pin`
   - `mgmt-username-auth`
   - `admin-manage-user`
   - `google-sheets-sync` *(code present, live sync remains disabled until Google credentials are configured)*
4. Confirm post-migration baseline counts:
   - **5** Business Units (`Machining Business Unit` active; Cutting, Fabrication, Bending, Powder inactive)
   - **6** Roles (`plant_head`, `operational_head`, `production_supervisor`, `quality_supervisor`, `in_process_inspection`, `employee`)
   - **2** 12-hour Shifts (`DAY`, `NIGHT`, `Asia/Kolkata`)
   - **0** demo jobs, **0** demo employees, **0** demo parts, **₹0.00** financial totals.

### Step B — Provision Exactly 1 Master Admin Account
1. Create the company-authorized Master Admin user in Supabase Auth (real company email + strong unique password; **no demo/temporary passwords**).
2. Insert the corresponding `management_profiles` row and `user_business_units` row with role `plant_head`.
3. Log in on the production URL and verify access to **Master Data**, **User Management**, **Device Management**, **Monthly Closing**, and **System Settings**.

### Step C — Build & Publish Production Web Bundle (Vercel HTTPS)
1. Copy `supabase/.env.prod-flutter.example` → `supabase/.env.prod-flutter.local` (Git-ignored) and enter the **Production** `SUPABASE_URL` and `SUPABASE_ANON_KEY` (never `service_role`!).
2. Run the fail-closed build script:
   ```powershell
   .\scripts\build_prod_web.ps1
   ```
   *(Automatically rejects `dikiomwndbkwborrxtum`, non-HTTPS URLs, or privileged keys!)*
3. Install & authenticate Vercel CLI, then publish `build/web_prod`:
   ```powershell
   npm i -g vercel
   vercel login
   vercel --prod build/web_prod
   ```
4. Configure custom domain (optional) and verify HTTPS certificate + GoRouter deep-link refresh (`/management`, `/employee`).

### Step D — Register Shop-Floor Tablets
1. Open the production HTTPS URL on each tablet in Chrome.
2. Log in as **Master Admin** → **Device Management** → **Enroll Device**.
3. Name each tablet clearly (e.g., `MACH-TAB-01`, `MACH-TAB-02`), assign **Machining Business Unit**, and verify status shows **Authorized**.
4. Log out of Master Admin. Confirm the tablet now displays the **Employee Login** screen and accepts 4-digit PINs only for authorized employees.

### Step E — Import Real Company Master Data (7-Sheet Excel)
1. Use **`VMI_ProTrack_Master_Data.xlsx`** (blank 7-sheet template, zero demo rows, validation covering 5,000 rows).
2. Fill sheets in order:
   1. `Employees`
   2. `Machines`
   3. `Parts`
   4. `Operations_Rates`
   5. `FPI`
   6. `Management_Users` *(no passwords/PINs in Excel!)*
   7. `Rejection_Reasons`
3. Upload via **Master Data → Upload Master Data**, review preview counts (**New / Updated / Unchanged / Invalid / Duplicate**), fix any flagged rows, and click **Confirm & Import**.
4. Convert any legacy `.tif` engineering drawings to **PDF or PNG** before bulk upload so tablet browsers render them directly.
5. Set individual 4-digit PINs for employees via **Master Data → Employee Master → Set/Reset PIN**.
