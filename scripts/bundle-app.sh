#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-debug}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="iNetwork"
APP_DIR="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "Building ${APP_NAME} (${CONFIG})..."
cd "${ROOT_DIR}"
swift build -c "${CONFIG}"

BIN_PATH="$(swift build -c "${CONFIG}" --show-bin-path)/${APP_NAME}"
BUNDLE_RES_PATH="$(swift build -c "${CONFIG}" --show-bin-path)/${APP_NAME}_${APP_NAME}.bundle"

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}/resources/Info.plist" "${CONTENTS_DIR}/Info.plist"

if [ -d "${BUNDLE_RES_PATH}" ]; then
  cp -R "${BUNDLE_RES_PATH}" "${RESOURCES_DIR}/"
fi

codesign --force --deep --sign - --entitlements "${ROOT_DIR}/resources/iNetwork.entitlements" "${APP_DIR}" 2>/dev/null || true

echo "Bundled successfully at: ${APP_DIR}"
