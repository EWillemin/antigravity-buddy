#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/AntigravityBuddy.app"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos13.0"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$BUILD_DIR"

clang -c -O2 -fobjc-arc -arch "$ARCH" -mmacosx-version-min=13.0 \
  "$ROOT_DIR/Sources/Bridge/TouchBarPrivate.m" \
  -o "$BUILD_DIR/TouchBarPrivate.o"

swiftc -O -target "$TARGET" \
  -import-objc-header "$ROOT_DIR/Sources/Bridge/TouchBarPrivate.h" \
  "$ROOT_DIR/Sources/Shared/BuddyModels.swift" \
  "$ROOT_DIR/Sources/App/BuddySettings.swift" \
  "$ROOT_DIR/Sources/App/StateStore.swift" \
  "$ROOT_DIR/Sources/App/MascotRenderer.swift" \
  "$ROOT_DIR/Sources/App/DetailsAndStatsView.swift" \
  "$ROOT_DIR/Sources/App/CommandsProvider.swift" \
  "$ROOT_DIR/Sources/App/TouchBarController.swift" \
  "$ROOT_DIR/Sources/App/AppDelegate.swift" \
  "$ROOT_DIR/Sources/App/main.swift" \
  "$BUILD_DIR/TouchBarPrivate.o" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Foundation \
  -o "$APP_BUNDLE/Contents/MacOS/AntigravityBuddy"

cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

swiftc -O -target "$TARGET" \
  "$ROOT_DIR/Sources/Shared/BuddyModels.swift" \
  "$ROOT_DIR/Sources/HookCLI/main.swift" \
  -framework Foundation \
  -o "$BUILD_DIR/antigravity-buddy-hook"

chmod +x "$BUILD_DIR/antigravity-buddy-hook"
codesign --force --sign - "$BUILD_DIR/antigravity-buddy-hook" >/dev/null 2>&1 || true

echo "Build OK: $APP_BUNDLE"
