#!/bin/bash
# Local pre-CI compile check.
#
# Runs the same xcodebuild archive invocation the release workflow uses, so a
# compile error surfaces here instead of after a 9-10 minute CI round trip.
#
# Run this from a normal Terminal window. It cannot run from inside another
# sandboxed process: macOS refuses to nest sandboxes, and both xcodebuild's
# SwiftPM resolution and the SwiftUI macro plugin server apply their own, so
# the build dies with "sandbox_exec: sandbox_apply: Operation not permitted".
#
# Usage:
#   bash scripts/local-build-check.sh            # compile check
#   EXPECTED_XCODE=27.0 bash scripts/...         # pin the toolchain (default)
#
# Exit code 0 means the archive built; 1 means it failed. The full log path is
# printed either way.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

EXPECTED_XCODE="${EXPECTED_XCODE:-27.0}"
ARCHIVE="${ARCHIVE_PATH:-/tmp/tonezero-local.xcarchive}"
LOG="${BUILD_LOG:-/tmp/tonezero-local-build.log}"
XCFRAMEWORK="Vendor/AirCard/AirliftFFI.xcframework"

fail() { printf '\n[FAIL] %s\n' "$1" >&2; exit 1; }

# --- 1. Toolchain parity with the release workflow -------------------------
command -v xcodebuild >/dev/null 2>&1 || fail "xcodebuild not found. Install Xcode and run: sudo xcode-select -s /Applications/Xcode.app"

ACTUAL_XCODE="$(xcodebuild -version 2>/dev/null | head -n 1 | awk '{print $2}')"
if [ "$ACTUAL_XCODE" != "$EXPECTED_XCODE" ]; then
  echo "[WARN] local Xcode is $ACTUAL_XCODE, release workflow uses $EXPECTED_XCODE."
  echo "       Results may differ; CI remains the publishing authority."
else
  echo "[OK]   Xcode $ACTUAL_XCODE (matches CI)"
fi
echo "[OK]   SDK $(xcrun --sdk iphoneos --show-sdk-version)"

# --- 2. Airlift static library --------------------------------------------
# CI rebuilds this from AirCard-iOS source every release and never commits it,
# so a fresh clone has nothing to link against. Build it once and reuse it.
if [ ! -d "$XCFRAMEWORK" ]; then
  echo "[..]   $XCFRAMEWORK missing, building it (needs rustup + cargo)"
  command -v cargo >/dev/null 2>&1 || fail "cargo not found. Install Rust: https://rustup.rs and add the iOS targets:
       rustup target add aarch64-apple-ios aarch64-apple-ios-sim"
  bash scripts/build-airlift-xcframework.sh || fail "Airlift build failed (see output above)"
else
  echo "[OK]   $XCFRAMEWORK present, reusing cached build"
fi

# --- 3. Archive with the exact CI settings --------------------------------
echo "[..]   building archive, log: $LOG"
rm -rf "$ARCHIVE"
xcodebuild archive \
  -project ToneZero.xcodeproj \
  -scheme ToneZero \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO > "$LOG" 2>&1
RC=$?

# The build rewrites SHA256SUMS for the locally built library; keep the tree
# clean because that file tracks the CI-built binaries, not this one.
git checkout -- Vendor/AirCard/SHA256SUMS 2>/dev/null || true

if [ $RC -ne 0 ]; then
  echo
  echo "================ ERRORS ================"
  grep -E "error:" "$LOG" | sort -u | head -n 30
  echo "========================================"
  echo "Full log: $LOG"
  fail "archive failed (exit $RC)"
fi

# Surface warnings too; they never fail the build but they drift into errors.
WARNINGS=$(grep -c "warning:" "$LOG" || true)
echo "[OK]   archive built (${WARNINGS} warnings, see $LOG)"

# --- 4. Report the shipped version ---------------------------------------
APP="$ARCHIVE/Products/Applications/ToneZero.app/Info.plist"
if [ -f "$APP" ]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP")
  BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP")
  echo "[OK]   version $VERSION (build $BUILD)"

  PROJECT_VERSION=$(grep -m 1 "MARKETING_VERSION" ToneZero.xcodeproj/project.pbxproj | sed 's/.*= //; s/;//')
  if [ "$VERSION" != "$PROJECT_VERSION" ]; then
    echo "[WARN] built $VERSION but MARKETING_VERSION is $PROJECT_VERSION"
  fi

  TAG=$(git describe --tags --exact-match 2>/dev/null || true)
  if [ -n "$TAG" ] && [ "$TAG" != "v$VERSION" ]; then
    echo "[WARN] checked out tag $TAG does not match version $VERSION"
    echo "       Remember to bump MARKETING_VERSION before tagging."
  fi
fi

echo
echo "Local pre-check passed. Push the code, then push the v* tag to publish."
