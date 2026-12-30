#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/app"
VERSION="${1:-$(awk '/^version:/{split($2,a,"+"); print a[1]; exit}' "$APP_DIR/pubspec.yaml")}"
OUT_DIR="${2:-$ROOT_DIR/dist}"

APP_BUNDLE="$APP_DIR/build/macos/Build/Products/Release/smartisan_notes_neo.app"
DISPLAY_APP_NAME="锤子便签 Neo.app"
VOLUME_NAME="锤子便签 Neo ${VERSION}"
DMG_NAME="SmartisanNotesNeo-v${VERSION}-macos-arm64.dmg"
DMG_PATH="$OUT_DIR/$DMG_NAME"

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: macOS Release app bundle not found at: $APP_BUNDLE" >&2
  echo "Build it first with: ./scripts/build_rust.sh macos && (cd app && flutter build macos --release)" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/smartisan_dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

echo "Staging $DISPLAY_APP_NAME..."
ditto "$APP_BUNDLE" "$STAGE_DIR/$DISPLAY_APP_NAME"
ln -s /Applications "$STAGE_DIR/Applications"

rm -f "$DMG_PATH"
echo "Creating DMG at $DMG_PATH..."
hdiutil create \
  -volname "$VOLUME_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

echo "Verifying DMG integrity..."
hdiutil verify "$DMG_PATH"

shasum -a 256 "$DMG_PATH"
echo "DMG packaging complete: $DMG_PATH"
