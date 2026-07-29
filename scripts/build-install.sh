#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
BUILD_DIR="${PROJECT_DIR}/build"
BUILD_APP="${BUILD_DIR}/Clamshell Toggle.app"
INSTALL_DIR="${HOME}/Applications"
INSTALL_APP="${INSTALL_DIR}/Clamshell Toggle.app"
EXECUTABLE_NAME="ClamshellToggle"

/bin/mkdir -p "${BUILD_APP}/Contents/MacOS"
/usr/bin/clang \
  -fobjc-arc \
  -fblocks \
  -Wall \
  -Wextra \
  -framework Cocoa \
  "${PROJECT_DIR}/Sources/main.m" \
  -o "${BUILD_APP}/Contents/MacOS/${EXECUTABLE_NAME}"

/bin/cp "${PROJECT_DIR}/Resources/Info.plist" "${BUILD_APP}/Contents/Info.plist"
/bin/chmod 755 "${BUILD_APP}/Contents/MacOS/${EXECUTABLE_NAME}"
/usr/bin/codesign --force --deep --sign - "${BUILD_APP}"

/bin/mkdir -p "${INSTALL_DIR}"
/usr/bin/ditto "${BUILD_APP}" "${INSTALL_APP}"
/usr/bin/codesign --verify --deep --strict "${INSTALL_APP}"

/usr/bin/pkill -x "${EXECUTABLE_NAME}" 2>/dev/null || true
/usr/bin/open "${INSTALL_APP}"

echo "설치 완료: ${INSTALL_APP}"
