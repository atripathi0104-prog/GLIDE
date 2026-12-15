#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="GLIDE"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

if [[ -d "/Library/Developer/CommandLineTools" ]] && [[ -z "${DEVELOPER_DIR:-}" ]]; then
    export DEVELOPER_DIR="/Library/Developer/CommandLineTools"
fi

CACHE_ROOT="${TMPDIR:-/tmp}/glide-swiftpm-cache"
mkdir -p "${CACHE_ROOT}" "${TMPDIR:-/tmp}/glide-clang-cache"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-${TMPDIR:-/tmp}/glide-clang-cache}"

echo "Generating app icon..."
swift "${ROOT_DIR}/scripts/generate_icon.swift" "${ROOT_DIR}/Resources/GLIDE.icns"

echo "Building ${APP_NAME} (release)..."
cd "${ROOT_DIR}"
swift build -c release \
    --disable-sandbox \
    --cache-path "${CACHE_ROOT}" \
    --config-path "${CACHE_ROOT}/config" \
    --security-path "${CACHE_ROOT}/security"

BIN_PATH="$(swift build -c release --show-bin-path \
    --disable-sandbox \
    --cache-path "${CACHE_ROOT}" \
    --config-path "${CACHE_ROOT}/config" \
    --security-path "${CACHE_ROOT}/security")/${APP_NAME}"

if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
cp "${ROOT_DIR}/Resources/GLIDE.icns" "${RESOURCES_DIR}/GLIDE.icns"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# Sign with a stable identifier-based designated requirement so macOS permissions persist across rebuilds.
codesign --force --deep --sign - -r='designated => identifier "com.glide-oss.GLIDE"' "${APP_BUNDLE}" || true

echo "Done! App bundle created at: ${APP_BUNDLE}"
echo "To run: open \"${APP_BUNDLE}\""
