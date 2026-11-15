#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="FocusBright"
OUT_DIR="build"
APP="$OUT_DIR/$APP_NAME.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/$APP_NAME"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/THIRD_PARTY_NOTICES.md"
echo -n "APPL????" > "$APP/Contents/PkgInfo"

IDENTITY="${CODE_SIGN_IDENTITY:--}"
codesign --force --sign "$IDENTITY" --identifier "dev.petterp.FocusBright" "$APP"
codesign --verify --verbose=2 "$APP"
echo "built: $APP"
