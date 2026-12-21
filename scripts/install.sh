#!/bin/zsh
# Build halftone, put it on PATH, seed a config, and (optionally) start it at login.
#   scripts/install.sh            build + install binary + config
#   scripts/install.sh --agent    also run `halftone live` at login via a LaunchAgent
#   scripts/install.sh --remove   stop and remove the LaunchAgent
set -euo pipefail
cd "${0:A:h}/.."
REPO=$PWD
BIN="$HOME/.local/bin/halftone"
CONF="$HOME/.config/halftone/config.json"
LABEL="local.halftone.live"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

if [[ "${1:-}" == "--remove" ]]; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "LaunchAgent removed."
  exit 0
fi

swift build -c release
mkdir -p "${BIN:h}"
cp .build/release/halftone "$BIN"
echo "installed $BIN"

if [[ ! -f "$CONF" ]]; then
  "$BIN" set source="$REPO/red_distortion_4.heic" >/dev/null
  echo "created $CONF (source: red_distortion_4.heic)"
fi

if [[ "${1:-}" == "--agent" ]]; then
  mkdir -p "${PLIST:h}"
  cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$BIN</string><string>live</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardErrorPath</key><string>/tmp/halftone.log</string>
</dict></plist>
PL
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  echo "LaunchAgent started; halftone live now runs at login. Remove with: scripts/install.sh --remove"
fi
