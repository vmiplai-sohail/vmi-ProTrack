# VMI ProTrack — Build Environment Guard
# Fails immediately if `build/web_dev` is accidentally built in DEMO mode
# or if `build/web` leaks the development Supabase project reference.
param(
  [string]$DevDir = "build\web_dev",
  [string]$DemoDir = "build\web",
  [string]$ExpectedDevRef = "dikiomwndbkwborrxtum"
)

$ErrorActionPreference = "Stop"
$devJs = Join-Path $DevDir "main.dart.js"
$demoJs = Join-Path $DemoDir "main.dart.js"

if (-not (Test-Path $devJs)) { throw "Missing DEV bundle: $devJs" }
if (-not (Test-Path $demoJs)) { throw "Missing DEMO bundle: $demoJs" }

$devContent = Get-Content $devJs -Raw
$demoContent = Get-Content $demoJs -Raw

if ($devContent -notmatch $ExpectedDevRef) {
  throw "FAIL: $devJs does NOT contain expected Supabase project ref '$ExpectedDevRef'. Rebuild with --dart-define=APP_ENV=dev --dart-define-from-file=supabase/.env.dev-flutter.local!"
}
if ($demoContent -match $ExpectedDevRef) {
  throw "FAIL: $demoJs unexpectedly contains DEV Supabase ref '$ExpectedDevRef'. Rebuild DEMO with --dart-define=APP_ENV=demo!"
}
if ($devContent -match "citgjlmaxrpelnhbqrnu" -or $demoContent -match "citgjlmaxrpelnhbqrnu") {
  throw "FAIL: Unauthorized Supabase project ref detected in bundle!"
}

Write-Output "PASS: DEMO bundle isolated (in-memory) & DEV bundle verified for '$ExpectedDevRef'!"
