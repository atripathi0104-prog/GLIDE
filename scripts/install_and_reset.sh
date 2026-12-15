#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_APP="${ROOT_DIR}/dist/GLIDE.app"
DEST_APP="/Applications/GLIDE.app"
BUNDLE_ID="com.glide-oss.GLIDE"

if [[ ! -d "${SRC_APP}" ]]; then
    echo "dist/GLIDE.app not found — building first..."
    "${ROOT_DIR}/scripts/package_app.sh"
fi

echo "1. Stopping any running GLIDE process..."
killall GLIDE 2>/dev/null || true
sleep 0.5

echo "2. Installing GLIDE.app to /Applications/GLIDE.app..."
rm -rf "${DEST_APP}"
cp -R "${SRC_APP}" "${DEST_APP}"
xattr -cr "${DEST_APP}" || true

echo "3. Clearing stale macOS TCC permission cache for ${BUNDLE_ID}..."
tccutil reset All "${BUNDLE_ID}" || true

echo "4. Launching /Applications/GLIDE.app..."
open -n "${DEST_APP}"

echo ""
echo "Done! Note: macOS protects Privacy toggles with SIP, so Terminal cannot flip them to ON automatically."
echo "In GLIDE: open Settings (gear icon) -> Permissions -> click 'Request All Permissions',"
echo "or toggle GLIDE ON in System Settings -> Privacy & Security (pointing to /Applications/GLIDE.app)."
