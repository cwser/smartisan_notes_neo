#!/usr/bin/env bash
set -euo pipefail

# Standardized local release builder for Smartisan Notes Neo (macOS DMG, Android APKs, iOS unsigned IPA).
# Reads version from app/pubspec.yaml (single source of truth) and outputs normalized artifacts into dist/v<VERSION>/.
#
# Usage:
#   ./scripts/package_release.sh [--skip-rust]

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/app"
SKIP_RUST=0

for arg in "$@"; do
  case "$arg" in
    --skip-rust) SKIP_RUST=1 ;;
    -h|--help)
      echo "Usage: $0 [--skip-rust]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 1
      ;;
  esac
done

# Ensure toolchains are discoverable in non-interactive shells
export PATH="$HOME/.cargo/bin:$HOME/sdks/flutter/bin:/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"
if [[ -z "${JAVA_HOME:-}" ]]; then
  for candidate in \
    "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home" \
    "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home" \
    "/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home"; do
    if [[ -d "$candidate" ]]; then
      export JAVA_HOME="$candidate"
      export PATH="$JAVA_HOME/bin:$PATH"
      break
    fi
  done
fi
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/homebrew/share/android-commandlinetools}}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"

# Parse version: X.Y.Z+BUILD from app/pubspec.yaml
RAW_VERSION="$(awk '/^version:/{print $2; exit}' "$APP_DIR/pubspec.yaml")"
VERSION_NAME="${RAW_VERSION%%+*}"
BUILD_NUMBER="${RAW_VERSION#*+}"
if [[ -z "$VERSION_NAME" || -z "$BUILD_NUMBER" || "$VERSION_NAME" == "$RAW_VERSION" ]]; then
  echo "Error: app/pubspec.yaml version must be in 'MAJOR.MINOR.PATCH+BUILD' format (got: '$RAW_VERSION')" >&2
  exit 1
fi

TAG="v${VERSION_NAME}"
OUT_DIR="$ROOT_DIR/dist/$TAG"
mkdir -p "$OUT_DIR"

EXPECTED_ANDROID_ID="com.smartisanneo.smartisan_notes_neo"
EXPECTED_APPLE_ID="com.smartisanneo.smartisanNotesNeo"

echo "============================================================"
echo "Smartisan Notes Neo Standardized Release Build"
echo "  Version:      $VERSION_NAME (build $BUILD_NUMBER)"
echo "  Release Tag:  $TAG"
echo "  Output Dir:   $OUT_DIR"
echo "============================================================"

if [[ "$SKIP_RUST" -eq 0 ]]; then
  echo "[1/5] Building Rust FFI native libraries (macOS, iOS, Android)..."
  "$ROOT_DIR/scripts/build_rust.sh" all
else
  echo "[1/5] Skipping Rust rebuild (--skip-rust)."
fi

echo "[2/5] Fetching Flutter dependencies..."
(cd "$APP_DIR" && flutter pub get)

echo "[3/5] Building macOS Release & packaging DMG..."
(cd "$APP_DIR" && flutter build macos --release --build-name="$VERSION_NAME" --build-number="$BUILD_NUMBER")
"$ROOT_DIR/scripts/package_macos_dmg.sh" "$VERSION_NAME" "$OUT_DIR"

# Verify macOS bundle ID & version inside built app
MAC_PLIST="$APP_DIR/build/macos/Build/Products/Release/smartisan_notes_neo.app/Contents/Info.plist"
MAC_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$MAC_PLIST")"
MAC_VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$MAC_PLIST")"
MAC_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$MAC_PLIST")"
if [[ "$MAC_ID" != "$EXPECTED_APPLE_ID" || "$MAC_VER" != "$VERSION_NAME" || "$MAC_BUILD" != "$BUILD_NUMBER" ]]; then
  echo "Error: macOS metadata mismatch: id=$MAC_ID ver=$MAC_VER($MAC_BUILD)" >&2
  exit 1
fi

echo "[4/5] Building Android split APKs (arm64-v8a, x86_64)..."
(cd "$APP_DIR" && flutter build apk --release --target-platform android-arm64,android-x64 --split-per-abi --build-name="$VERSION_NAME" --build-number="$BUILD_NUMBER")
ARM64_APK="$OUT_DIR/SmartisanNotesNeo-${TAG}-android-arm64-v8a.apk"
X64_APK="$OUT_DIR/SmartisanNotesNeo-${TAG}-android-x86_64.apk"
cp "$APP_DIR/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk" "$ARM64_APK"
cp "$APP_DIR/build/app/outputs/flutter-apk/app-x86_64-release.apk" "$X64_APK"

# Verify Android package ID & version via aapt2 if available
AAPT2="$(find "$ANDROID_HOME/build-tools" -name aapt2 2>/dev/null | sort -V | tail -n 1 || true)"
if [[ -n "$AAPT2" ]]; then
  for apk in "$ARM64_APK" "$X64_APK"; do
    pkg_line="$("$AAPT2" dump badging "$apk" | grep '^package:')"
    echo "  Verified $(basename "$apk"): $pkg_line"
    echo "$pkg_line" | grep -q "name='${EXPECTED_ANDROID_ID}'" || { echo "Error: Android package ID mismatch in $apk" >&2; exit 1; }
    echo "$pkg_line" | grep -q "versionName='${VERSION_NAME}'" || { echo "Error: Android versionName mismatch in $apk" >&2; exit 1; }
  done
fi

echo "[5/5] Building iOS unsigned IPA..."
(cd "$APP_DIR" && flutter build ios --release --no-codesign --build-name="$VERSION_NAME" --build-number="$BUILD_NUMBER")
IOS_APP="$APP_DIR/build/ios/iphoneos/Runner.app"
IOS_PLIST="$IOS_APP/Info.plist"
IOS_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$IOS_PLIST")"
IOS_VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$IOS_PLIST")"
IOS_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$IOS_PLIST")"
if [[ "$IOS_ID" != "$EXPECTED_APPLE_ID" || "$IOS_VER" != "$VERSION_NAME" || "$IOS_BUILD" != "$BUILD_NUMBER" ]]; then
  echo "Error: iOS metadata mismatch: id=$IOS_ID ver=$IOS_VER($IOS_BUILD)" >&2
  exit 1
fi

IOS_IPA="$OUT_DIR/SmartisanNotesNeo-${TAG}-ios-unsigned.ipa"
IPA_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/smartisan_ipa.XXXXXX")"
trap 'rm -rf "$IPA_STAGE"' EXIT
mkdir -p "$IPA_STAGE/Payload"
ditto "$IOS_APP" "$IPA_STAGE/Payload/Runner.app"
rm -f "$IOS_IPA"
(cd "$IPA_STAGE" && zip -qry "$IOS_IPA" Payload)

echo "=== Local release artifacts ($TAG) ==="
ls -lh "$OUT_DIR"
(
  cd "$OUT_DIR"
  shasum -a 256 \
    "SmartisanNotesNeo-${TAG}-android-arm64-v8a.apk" \
    "SmartisanNotesNeo-${TAG}-android-x86_64.apk" \
    "SmartisanNotesNeo-${TAG}-ios-unsigned.ipa" \
    "SmartisanNotesNeo-${TAG}-macos-arm64.dmg" | tee SHA256SUMS.local.txt
)
echo "Done! Next: commit, tag '$TAG', push, create GitHub Release, and wait for Windows CI."
