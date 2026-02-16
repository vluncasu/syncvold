#!/usr/bin/env bash
set -euo pipefail
PLIST="${HOME}/Library/LaunchAgents/com.terabitlab.syncvold.plist"
if launchctl list | grep -q com.terabitlab.syncvold; then
  launchctl bootout "gui/$UID/com.terabitlab.syncvold" || true
fi
rm -f "$PLIST" "${HOME}/.local/bin/syncvold"
echo "Removed."
