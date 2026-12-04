#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DEST="/Applications/AntigravityBuddy.app"
PLUGIN_DEST="$HOME/.gemini/config/plugins/antigravity-buddy"
SUPPORT_DIR="$HOME/Library/Application Support/AntigravityBuddy"
LAUNCH_PLIST="$HOME/Library/LaunchAgents/com.kiki.antigravitybuddy.plist"

uninstall_all() {
  pkill -x AntigravityBuddy 2>/dev/null || true
  if [[ -f "$LAUNCH_PLIST" ]]; then
    launchctl unload "$LAUNCH_PLIST" 2>/dev/null || true
    rm -f "$LAUNCH_PLIST"
  fi
  rm -rf "$APP_DEST" "$PLUGIN_DEST" "$SUPPORT_DIR"
  defaults delete com.kiki.antigravitybuddy 2>/dev/null || true
  echo "Antigravity Buddy complètement désinstallé."
  exit 0
}

ENABLE_LOGIN=0
for arg in "$@"; do
  case "$arg" in
    --uninstall)
      uninstall_all
      ;;
    --login)
      ENABLE_LOGIN=1
      ;;
    *)
      echo "Usage: $0 [--login | --uninstall]" >&2
      exit 1
      ;;
  esac
done

"$ROOT_DIR/build.sh"

pkill -x AntigravityBuddy 2>/dev/null || true
sleep 0.2

rm -rf "$APP_DEST"
cp -R "$ROOT_DIR/build/AntigravityBuddy.app" "$APP_DEST"

mkdir -p "$PLUGIN_DEST/bin"
cp "$ROOT_DIR/plugin/plugin.json" "$PLUGIN_DEST/plugin.json"
cp "$ROOT_DIR/plugin/hooks.json" "$PLUGIN_DEST/hooks.json"
cp "$ROOT_DIR/build/antigravity-buddy-hook" "$PLUGIN_DEST/bin/antigravity-buddy-hook"
chmod +x "$PLUGIN_DEST/bin/antigravity-buddy-hook"

if [[ "$ENABLE_LOGIN" -eq 1 ]]; then
  mkdir -p "$(dirname "$LAUNCH_PLIST")"
  cat > "$LAUNCH_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.kiki.antigravitybuddy</string>
  <key>ProgramArguments</key>
  <array>
    <string>/Applications/AntigravityBuddy.app/Contents/MacOS/AntigravityBuddy</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
</dict>
</plist>
PLIST
fi

open "$APP_DEST"
echo "Installé dans $APP_DEST et lancé."
