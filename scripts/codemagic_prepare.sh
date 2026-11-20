#!/bin/bash
# Steps run before the archive by the "TestFlight (iOS)" workflow of codemagic.yaml:
#   1. check that the four App Store Connect values are there and readable;
#   2. generate TrafficSimulation.xcodeproj with XcodeGen (project.yml);
#   3. resolve the Swift packages.
# Same steps as Bobine's scripts/codemagic_prepare.sh, where they work.
# Usage (codemagic.yaml): bash scripts/codemagic_prepare.sh
set -euo pipefail

echo "=== Check the App Store Connect API key ==="
missing=0
for name in APP_STORE_CONNECT_KEY_ID APP_STORE_CONNECT_ISSUER_ID APP_STORE_CONNECT_KEY_P8 APPLE_TEAM_ID; do
  if [ -z "${!name:-}" ]; then
    echo "error: variable $name is missing from the app_store_3 group (Codemagic > traffic-simulation > Environment variables)"
    missing=1
  fi
done
[ "$missing" = 0 ] || exit 1

key_id=$(printf '%s' "$APP_STORE_CONNECT_KEY_ID" | tr -d '[:space:]')
issuer_id=$(printf '%s' "$APP_STORE_CONNECT_ISSUER_ID" | tr -d '[:space:]')
team_id=$(printf '%s' "$APPLE_TEAM_ID" | tr -d '[:space:]')
if ! [[ "$key_id" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "error: APP_STORE_CONNECT_KEY_ID must be the 10-character Key ID of the API key"
  exit 1
fi
if ! [[ "$issuer_id" =~ ^[0-9a-fA-F-]{36}$ ]]; then
  echo "error: APP_STORE_CONNECT_ISSUER_ID must be the 36-character Issuer ID"
  exit 1
fi
if ! [[ "$team_id" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "error: APPLE_TEAM_ID must be the 10-character Team ID"
  exit 1
fi

key_dir="$(mktemp -d)"
trap 'rm -rf "$key_dir"' EXIT
printf '%s\n' "$APP_STORE_CONNECT_KEY_P8" | tr -d '\r' > "$key_dir/AuthKey.p8"
if ! ruby -ropenssl -e 'OpenSSL::PKey.read(File.read(ARGV[0]))' "$key_dir/AuthKey.p8" 2>/dev/null; then
  echo "error: APP_STORE_CONNECT_KEY_P8 is not a readable private key. Paste the whole .p8 file,"
  echo "       including the BEGIN PRIVATE KEY and END PRIVATE KEY lines."
  exit 1
fi
echo "API key: Key ID, Issuer ID and Team ID well formed, .p8 file readable"

echo "=== Generate the Xcode project ==="
export HOMEBREW_NO_AUTO_UPDATE=1
brew install xcodegen
xcodegen generate
xcodebuild -version

echo "=== Resolve the Swift packages ==="
# Only the local TrafficEngine package for now: no download.
xcodebuild -resolvePackageDependencies -project TrafficSimulation.xcodeproj -scheme TrafficSimulation
