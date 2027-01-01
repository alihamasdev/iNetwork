#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="iNetwork"
APP_BUNDLE="${APP_NAME}.app"
INFO_PLIST="${ROOT_DIR}/resources/Info.plist"
VERSION="${APP_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${INFO_PLIST}" 2>/dev/null || echo "1.0.0")}"
DMG_NAME="${APP_NAME}-${VERSION}-arm64.dmg"
BUILD_DIR="${ROOT_DIR}/build"
APP_PATH="${BUILD_DIR}/${APP_BUNDLE}"
DMG_PATH="${BUILD_DIR}/${DMG_NAME}"
BG_IMAGE="${ROOT_DIR}/resources/dmg-background.png"
DS_STORE_SCRIPT="${ROOT_DIR}/scripts/build-ds-store.py"
STAGE_DIR="$(mktemp -d)"

trap 'rm -rf "${STAGE_DIR}"' EXIT

if [ ! -f "${BG_IMAGE}" ]; then
  echo "Generating DMG background artwork..."
  swift "${ROOT_DIR}/scripts/generate-dmg-background.swift" "${BG_IMAGE}"
  sips -s dpiWidth 144 -s dpiHeight 144 "${BG_IMAGE}" >/dev/null
fi

"${ROOT_DIR}/scripts/bundle-app.sh" release

# Copy app bundle preserving code signatures and metadata
ditto "${APP_PATH}" "${STAGE_DIR}/${APP_BUNDLE}"
ln -s /Applications "${STAGE_DIR}/Applications"

# Stage hidden background artwork
mkdir -p "${STAGE_DIR}/.background"
cp "${BG_IMAGE}" "${STAGE_DIR}/.background/background.png"
chflags hidden "${STAGE_DIR}/.background" 2>/dev/null || true

# Stage custom DMG volume icon if present
if [ -f "${APP_PATH}/Contents/Resources/AppIcon.icns" ]; then
  cp "${APP_PATH}/Contents/Resources/AppIcon.icns" "${STAGE_DIR}/.VolumeIcon.icns"
  chflags hidden "${STAGE_DIR}/.VolumeIcon.icns" 2>/dev/null || true
fi

# Generate Finder layout (.DS_Store) headlessly — works locally and in GitHub Actions CI
python3 "${DS_STORE_SCRIPT}" \
  --output "${STAGE_DIR}/.DS_Store" \
  --volume-name "${APP_NAME}" \
  --app-name "${APP_BUNDLE}" \
  --background-folder ".background" \
  --background-file "background.png" \
  --window-x 200 \
  --window-y 140 \
  --window-width 660 \
  --window-height 428 \
  --icon-size 128 \
  --text-size 13 \
  --app-x 180 \
  --app-y 220 \
  --apps-x 480 \
  --apps-y 220

# Create compressed HFS+ DMG with retries for transient CI "Resource busy" errors
DMG_CREATE_RETRIES=3
for attempt in $(seq 1 "${DMG_CREATE_RETRIES}"); do
  rm -f "${DMG_PATH}"
  if hdiutil create \
    -srcfolder "${STAGE_DIR}" \
    -volname "${APP_NAME}" \
    -fs HFS+ \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    "${DMG_PATH}"; then
    break
  fi

  if [ "${attempt}" -eq "${DMG_CREATE_RETRIES}" ]; then
    echo "Error: hdiutil create failed after ${DMG_CREATE_RETRIES} attempts." >&2
    exit 1
  fi

  echo "hdiutil reported an error (attempt ${attempt}/${DMG_CREATE_RETRIES}); retrying in 2s..." >&2
  sleep 2
done

# Clean up intermediate build/iNetwork.app so testing happens strictly from the DMG -> /Applications
rm -rf "${APP_PATH}"

echo "Styled DMG created at: ${DMG_PATH}"
