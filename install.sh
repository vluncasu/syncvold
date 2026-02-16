#!/usr/bin/env bash
set -euo pipefail
APP_BIN="${HOME}/.local/bin/syncvold"
AGENTS_DIR="${HOME}/Library/LaunchAgents"
PLIST="${AGENTS_DIR}/com.terabitlab.syncvold.plist"
mkdir -p "$(dirname "$APP_BIN")" "$AGENTS_DIR"

if [[ ! -x ".build/release/syncvold" ]]; then
  swift build -c release
fi
install -m 755 .build/release/syncvold "$APP_BIN"

ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --targets|--step) ARGS+=("$1" "$2"); shift 2;;
    --follow|--no-follow|--keys) ARGS+=("$1"); shift;;
    *) echo "Unknown arg $1"; exit 1;;
  esac
done
[[ ${#ARGS[@]} -gt 0 ]] || { echo "usage: ./install.sh --targets \"A,B\" [--keys --step 0.05|--follow]"; exit 1; }

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.terabitlab.syncvold</string>
  <key>ProgramArguments</key><array>
    <string>${APP_BIN}</string>
EOF
for a in "${ARGS[@]}"; do
  esc=$(printf '%s' "$a" | python3 -c 'import sys,xml.sax.saxutils as s;print(s.escape(sys.stdin.read()))')
  printf '    <string>%s</string>\n' "$esc" >> "$PLIST"
done
cat >> "$PLIST" <<'EOF'
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/tmp/syncvold.out</string>
  <key>StandardErrorPath</key><string>/tmp/syncvold.err</string>
</dict>
</plist>
EOF

if launchctl list | grep -q com.terabitlab.syncvold; then
  launchctl bootout "gui/$UID/com.terabitlab.syncvold" || true
fi
launchctl bootstrap "gui/$UID" "$PLIST"
launchctl kickstart -k "gui/$UID/com.terabitlab.syncvold"
echo "Installed."
