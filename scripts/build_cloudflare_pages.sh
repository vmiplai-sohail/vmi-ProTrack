#!/usr/bin/env bash
set -euo pipefail

# Linux-compatible production build script for Cloudflare Pages (VMI ProTrack).
# Fails closed if required production configuration is missing or unsafe.

FLUTTER_VERSION="${FLUTTER_VERSION:-stable}"

if [[ -z "${SUPABASE_URL:-}" ]]; then
  echo "ERROR: SUPABASE_URL environment variable is required for production build." >&2
  exit 1
fi

if [[ -z "${SUPABASE_ANON_KEY:-}" ]]; then
  echo "ERROR: SUPABASE_ANON_KEY (publishable client key) is required for production build." >&2
  exit 1
fi

if [[ "${SUPABASE_URL}" != https://* ]]; then
  echo "ERROR: SUPABASE_URL must use https:// in production." >&2
  exit 1
fi

if echo "${SUPABASE_ANON_KEY}" | grep -qiE "service_role|supabase_secret"; then
  echo "ERROR: Privileged service_role key MUST NOT be passed to Flutter Web builds." >&2
  exit 1
fi

if ! command -v flutter >/dev/null 2>&1; then
  echo "Installing Flutter SDK (${FLUTTER_VERSION})..."
  git clone --depth 1 --branch "${FLUTTER_VERSION}" https://github.com/flutter/flutter.git "$HOME/flutter"
  export PATH="$HOME/flutter/bin:$PATH"
fi

flutter --version
flutter config --enable-web --no-analytics
flutter pub get --enforce-lockfile

echo "Building VMI ProTrack Web (PRODUCTION, APP_ENV=prod)..."
flutter build web --release \
  --dart-define=APP_ENV=prod \
  --dart-define="SUPABASE_URL=${SUPABASE_URL}" \
  --dart-define="SUPABASE_ANON_KEY=${SUPABASE_ANON_KEY}" \
  -o build/web

# Verify SPA routing & headers files are present in output
test -f build/web/index.html
test -f build/web/_redirects
test -f build/web/_headers

# Sanity guard: ensure no service_role secret slipped into JS bundle
if grep -rqi "SUPABASE_SERVICE_ROLE_KEY" build/web/main.dart.js; then
  echo "ERROR: Forbidden key identifier detected in compiled bundle." >&2
  exit 1
fi

echo "SUCCESS: Production bundle ready at build/web"
