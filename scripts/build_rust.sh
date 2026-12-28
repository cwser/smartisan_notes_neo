#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RUST_DIR="$ROOT_DIR/rust"
APP_DIR="$ROOT_DIR/app"
TARGET="${1:-all}"

export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-/opt/homebrew/share/android-commandlinetools/ndk/28.2.13676358}"

build_macos() {
  echo "Building Rust FFI staticlib for macOS (aarch64-apple-darwin)..."
  (cd "$RUST_DIR" && cargo build --release -p smartisan-ffi --target aarch64-apple-darwin)
  mkdir -p "$APP_DIR/macos/RustCore"
  cp "$RUST_DIR/target/aarch64-apple-darwin/release/libsmartisan_ffi.a" "$APP_DIR/macos/RustCore/libsmartisan_ffi.a"
}

build_ios() {
  echo "Building Rust FFI staticlib for iOS (device + simulator)..."
  (cd "$RUST_DIR" && cargo build --release -p smartisan-ffi --target aarch64-apple-ios)
  (cd "$RUST_DIR" && cargo build --release -p smartisan-ffi --target aarch64-apple-ios-sim)
  mkdir -p "$APP_DIR/ios/RustCore/device" "$APP_DIR/ios/RustCore/sim"
  cp "$RUST_DIR/target/aarch64-apple-ios/release/libsmartisan_ffi.a" "$APP_DIR/ios/RustCore/device/libsmartisan_ffi.a"
  cp "$RUST_DIR/target/aarch64-apple-ios-sim/release/libsmartisan_ffi.a" "$APP_DIR/ios/RustCore/sim/libsmartisan_ffi.a"
}

build_android() {
  echo "Building Rust FFI shared libs for Android (arm64-v8a + x86_64)..."
  local jni_dir="$APP_DIR/android/app/src/main/jniLibs"
  mkdir -p "$jni_dir"
  (cd "$RUST_DIR" && cargo ndk -t arm64-v8a -t x86_64 -o "$jni_dir" build --release -p smartisan-ffi)
}

case "$TARGET" in
  macos) build_macos ;;
  ios) build_ios ;;
  android) build_android ;;
  all)
    build_macos
    build_ios
    build_android
    ;;
  *)
    echo "Usage: $0 [ios|android|macos|all]"
    exit 1
    ;;
esac

echo "Rust FFI build ($TARGET) complete."
