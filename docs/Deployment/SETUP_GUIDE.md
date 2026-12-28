# VMIPL ProTrack — Setup Guide

## Prerequisites
- **Flutter SDK:** `3.50.3` (stable) or compatible 3.x release
- **Dart SDK:** `3.14.3`
- **Browser:** Google Chrome or Microsoft Edge (for Web development & preview)
- **Git:** `2.47+`
- **Android SDK (future APK):** Detected at `C:\Android\Sdk`

## Quick Start (Stage 1 Demo Mode)
1. Install dependencies:
   ```powershell
   flutter pub get
   ```
2. Run static analysis & automated tests:
   ```powershell
   flutter analyze
   flutter test
   ```
3. Launch locally in Chrome:
   ```powershell
   flutter run -d chrome --web-port 8080
   ```

## Environment Variables
Copy `.env.example` to `.env.local` when Stage 2 Supabase integration begins. Do **not** commit real keys to version control.

## Demo Access Credentials (Stage 1 Isolated Synthetic Data)
These work **only** in `APP_ENV=demo` and are completely isolated from production:

### Employee Tablet Portal
| Employee Code | Name | Type | Demo PIN |
|---|---|---|---|
| `00101` | Rajesh Patil | Direct (Machining) | `1234` |
| `00102` | Suresh Jadhav | Direct (Machining) | `1234` |
| `00103` | Anil More | Contract — Omkar Enterprises | `1234` |
| `00104` | Deepak Shinde | Direct (Machining) | `1234` |

*(Any of the 15 demo employees can be tapped or typed on the login screen; demo PIN is `1234`.)*

### Management Portal
Quick one-click demo sign-in buttons are provided for:
- **Plant Head** (`planthead@demo.vmipl.local`)
- **Operational Head** (`opshead@demo.vmipl.local`)
- **Production Supervisor — Machining** (`prod.machining@demo.vmipl.local`)
- **Quality Supervisor** (`quality1@demo.vmipl.local`)
