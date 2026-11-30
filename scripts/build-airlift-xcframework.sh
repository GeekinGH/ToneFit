#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AIRCARD_REPO="${AIRCARD_REPO:-https://github.com/mak5er/AirCard-iOS.git}"
AIRCARD_COMMIT="${AIRCARD_COMMIT:-40640c4d827aeab8d798285b57d24fcf6be070d0}"
BUILD_PARENT="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
BUILD_ROOT="$BUILD_PARENT/tonezero-aircard-$AIRCARD_COMMIT"
PATCH_FILE="$ROOT/scripts/airlift-read-file.patch"

# AirCard's build script otherwise defaults to a beta Xcode app that is not
# present on the GitHub runner. setup-xcode has already selected the right one.
export DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}"

# Preserve the cached Rust target dir across runs; only refresh the source tree.
TARGET_CACHE="$BUILD_ROOT/rust-core/target"
if [ -d "$TARGET_CACHE" ]; then
  cp -R "$TARGET_CACHE" "$BUILD_PARENT/airlift-target-cache"
fi
rm -rf "$BUILD_ROOT"
git clone --quiet --filter=blob:none "$AIRCARD_REPO" "$BUILD_ROOT"
git -C "$BUILD_ROOT" checkout --quiet --detach "$AIRCARD_COMMIT"

# Make the Rust LLVM nm available so verify-airlift.sh can inspect the
# patch-added symbols. The Xcode nm cannot read Rust's compiler_builtins
# objects (LLVM version mismatch).
echo "==> rust toolchain:"
command -v rustup || echo "WARNING: rustup not found"
command -v cargo || echo "WARNING: cargo not found"
rustup show active-toolchain 2>/dev/null || true
if command -v rustup >/dev/null 2>&1; then
  rustup component add llvm-tools-preview || true
fi

echo "==> applying patch"
git -C "$BUILD_ROOT" apply --check --3way "$PATCH_FILE"
git -C "$BUILD_ROOT" apply --3way "$PATCH_FILE"

echo "==> build-ios.sh contents:"
wc -l "$BUILD_ROOT/build-ios.sh"
head -5 "$BUILD_ROOT/build-ios.sh"

echo "==> building Rust static libs inline"
echo "BUILD_ROOT=$BUILD_ROOT"
ls -la "$BUILD_ROOT" | head -30
echo "--- rust-core ---"
ls -la "$BUILD_ROOT/rust-core" | head -30
if [ -d "$BUILD_PARENT/airlift-target-cache" ]; then
  mkdir -p "$BUILD_ROOT/rust-core/target"
  cp -R "$BUILD_PARENT/airlift-target-cache/." "$BUILD_ROOT/rust-core/target/"
  echo "==> restored cached Rust target"
fi
cd "$BUILD_ROOT/rust-core"
echo "cd ok"
# cargo/rustup are already on PATH on the xcode-27 runner; do not source
# ~/.cargo/env here — sourcing a missing file under `set -e` aborts the build.
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=${HOME}=/build"
export CFLAGS="${CFLAGS:-} -ffile-prefix-map=${HOME}=/build"
export TARGET_CFLAGS="${TARGET_CFLAGS:-} -ffile-prefix-map=${HOME}=/build"
rustup target add aarch64-apple-ios aarch64-apple-ios-sim 2>/dev/null || true
echo "==> cargo build device"
cargo build --release --target aarch64-apple-ios
echo "==> cargo build simulator"
cargo build --release --target aarch64-apple-ios-sim

echo "==> creating xcframework"
cd "$BUILD_ROOT"
rm -rf "$BUILD_ROOT/AirliftFFI.xcframework"
xcodebuild -create-xcframework \
  -library rust-core/target/aarch64-apple-ios/release/libairlift_ffi.a \
  -headers rust-core/include \
  -library rust-core/target/aarch64-apple-ios-sim/release/libairlift_ffi.a \
  -headers rust-core/include \
  -output "$BUILD_ROOT/AirliftFFI.xcframework"

rm -rf "$ROOT/Vendor/AirCard/AirliftFFI.xcframework"
cp -R "$BUILD_ROOT/AirliftFFI.xcframework" "$ROOT/Vendor/AirCard/AirliftFFI.xcframework"

cd "$ROOT"
{
  find Vendor/AirCard/AirliftFFI.xcframework -type f -print
  printf '%s\n' ToneZero/Airlift/GrappaHelper.h ToneZero/Airlift/GrappaHelper.m
} | LC_ALL=C sort | xargs shasum -a 256 > Vendor/AirCard/SHA256SUMS

echo "Built patched AirliftFFI from AirCard-iOS $AIRCARD_COMMIT"
