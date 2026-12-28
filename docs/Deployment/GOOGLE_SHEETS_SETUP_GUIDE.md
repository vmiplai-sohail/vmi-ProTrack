# VMI ProTrack — Google Sheets Live Integration Setup Guide

**Target Spreadsheet Name:** `VMI ProTrack – Central Production Database`

The server-side Edge Function (`google-sheets-sync`) and durable PostgreSQL outbox (`public.google_sheets_sync_outbox`) are already deployed and ready on `VMIPL-ProTrack-Dev`. **No Google private keys or passwords are stored in Flutter or Git.**

## Exact Steps for the Owner (One-Time Setup)

1. **Create Dedicated Google Account & Sheet**
   - Create a new Google Spreadsheet named **`VMI ProTrack – Central Production Database`**.
   - Restrict sharing strictly to authorized VMIPL management.
2. **Create Google Cloud Service Account**
   - Open Google Cloud Console → create project `vmi-protrack-sheets`.
   - Enable the **Google Sheets API**.
   - Go to **IAM & Admin → Service Accounts** → create `vmi-sheets-sync`.
   - Create a JSON key and download it securely (never paste it into chat or commit to Git).
3. **Share the Spreadsheet**
   - Copy the `client_email` from the JSON file.
   - Click **Share** on the Google Sheet and grant **Editor** access to that `client_email`.
4. **Configure Supabase Secret (Server-Side Only)**
   - Run securely in your terminal:
     ```powershell
     npx.cmd supabase secrets set --remote=dikiomwndbkwborrxtum GOOGLE_SERVICE_ACCOUNT_JSON="$(Get-Content path\to\service-account.json -Raw)"
     ```
5. **Connect in VMI ProTrack**
   - Log in as **Plant Head → Settings → Google Sheets Integration**.
   - Paste the Google Spreadsheet URL/ID and non-secret Service Account email → click **Save Settings**.
   - Click **Test Connection** (automatically creates all **20 tabs**).
   - Click **Sync Existing Records** to populate the initial reporting copy.

## Security Guarantee
One-way reporting only. Manual edits in Google Sheets never modify Supabase. Passwords, PINs, password hashes, access tokens, device secrets, and private signed drawing URLs are **never** synchronized.
