#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-debug}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${ROOT_DIR}/../.." && pwd)"
APP_NAME="iNetwork"
if [ "${CONFIG}" = "debug" ]; then
  DISPLAY_NAME="iNetwork Dev"
  BUNDLE_ID="com.inetwork.macos.dev"
  ICON_NAME="DevIcon"
  ICON_SOURCE="${ROOT_DIR}/resources/DevIcon.icon"
else
  DISPLAY_NAME="iNetwork"
  BUNDLE_ID="com.inetwork.macos"
  ICON_NAME="AppIcon"
  ICON_SOURCE="${ROOT_DIR}/resources/AppIcon.icon"
fi
APP_DIR="${ROOT_DIR}/build/${DISPLAY_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "Building ${APP_NAME} (${CONFIG}, arm64 Apple Silicon, macOS 27.3 SDK)..."
cd "${ROOT_DIR}"
SDK_VER="$(xcrun --show-sdk-version)"
swift build --arch arm64 -c "${CONFIG}" \
  -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "${SDK_VER}"

BIN_PATH="$(swift build --arch arm64 -c "${CONFIG}" --show-bin-path)/${APP_NAME}"
BUNDLE_RES_PATH="$(swift build --arch arm64 -c "${CONFIG}" --show-bin-path)/${APP_NAME}_${APP_NAME}.bundle"

mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
rm -rf "${RESOURCES_DIR}/${APP_NAME}_${APP_NAME}.bundle"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}/resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName ${DISPLAY_NAME}" "${CONTENTS_DIR}/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName ${DISPLAY_NAME}" "${CONTENTS_DIR}/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${BUNDLE_ID}" "${CONTENTS_DIR}/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIconFile ${ICON_NAME}" "${CONTENTS_DIR}/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIconName ${ICON_NAME}" "${CONTENTS_DIR}/Info.plist"
if [ -n "${APP_VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${APP_VERSION}" "${CONTENTS_DIR}/Info.plist"
fi
if [ -n "${APP_BUILD_NUMBER:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${APP_BUILD_NUMBER}" "${CONTENTS_DIR}/Info.plist"
fi
cp "${REPO_ROOT}/shared/oui-vendors.json" "${RESOURCES_DIR}/oui-vendors.json"

mkdir -p "${CONTENTS_DIR}/Library/LaunchAgents"
cp "${ROOT_DIR}/resources/com.inetwork.macos.monitor.plist" "${CONTENTS_DIR}/Library/LaunchAgents/com.inetwork.macos.monitor.plist"

if [ -d "${ICON_SOURCE}" ]; then
  echo "Compiling Liquid Glass app icon (${DISPLAY_NAME})..."
  ICON_PLIST_TMP="$(mktemp)"
  xcrun actool "${ICON_SOURCE}" \
    --compile "${RESOURCES_DIR}" \
    --output-format human-readable-text \
    --notices --warnings --errors \
    --app-icon "${ICON_NAME}" \
    --include-all-app-icons \
    --enable-on-demand-resources NO \
    --development-region en \
    --target-device mac \
    --minimum-deployment-target 15.0 \
    --platform macosx \
    --output-partial-info-plist "${ICON_PLIST_TMP}"
  rm -f "${ICON_PLIST_TMP}"
fi

if [ -d "${BUNDLE_RES_PATH}" ]; then
  cp -R "${BUNDLE_RES_PATH}" "${RESOURCES_DIR}/"
fi

SIGN_ID="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development:/ {print $2; exit}')"
if [ -n "${SIGN_ID}" ]; then
  echo "Signing with: ${SIGN_ID}"
  codesign --force --deep --sign "${SIGN_ID}" --entitlements "${ROOT_DIR}/resources/iNetwork.entitlements" "${APP_DIR}"
else
  codesign --force --deep --sign - --entitlements "${ROOT_DIR}/resources/iNetwork.entitlements" "${APP_DIR}" 2>/dev/null || true
fi

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ -x "${LSREGISTER}" ]; then
  "${LSREGISTER}" -f "${APP_DIR}" 2>/dev/null || true
fi

echo "Bundled successfully at: ${APP_DIR}"
