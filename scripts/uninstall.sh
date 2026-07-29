#!/bin/zsh

set -euo pipefail

INSTALL_APP="${HOME}/Applications/Clamshell Toggle.app"
EXECUTABLE="${INSTALL_APP}/Contents/MacOS/ClamshellToggle"

if [[ -x "${EXECUTABLE}" ]]; then
  "${EXECUTABLE}" --unregister-login 2>/dev/null || true
  "${EXECUTABLE}" --remove-privilege
fi

/usr/bin/pkill -x "ClamshellToggle" 2>/dev/null || true

if [[ -d "${INSTALL_APP}" ]]; then
  /usr/bin/osascript - "${INSTALL_APP}" <<'APPLESCRIPT'
on run arguments
  tell application "Finder" to delete POSIX file (item 1 of arguments)
end run
APPLESCRIPT
fi

echo "Clamshell Toggle을 제거했습니다. 앱은 휴지통에서 복구할 수 있습니다."
