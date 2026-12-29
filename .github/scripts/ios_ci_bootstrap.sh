#!/usr/bin/env bash
set -euo pipefail
sudo xcode-select -s /Applications/Xcode.app
xcodebuild -version
xcodebuild -version | grep -Fx "Xcode 26.6"
xcodebuild -version | grep -Fx "Build version 17F113"
swift --version
sw_vers
uname -m
XCODEGEN_VERSION="2.49.1"
XCODEGEN_SHA256="85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b"
ARCHIVE="$RUNNER_TEMP/xcodegen.zip"
UNPACK_DIR="$RUNNER_TEMP/xcodegen-unpacked"
INSTALL_DIR="$RUNNER_TEMP/xcodegen-bin"
python3 .github/scripts/idle_watchdog.py --idle-seconds 600 -- curl --fail --location --silent --show-error \
  --retry 5 --retry-all-errors --retry-delay 2 --retry-max-time 60 \
  "https://github.com/yonaskolb/XcodeGen/releases/download/${XCODEGEN_VERSION}/xcodegen.zip" \
  --output "$ARCHIVE"
echo "${XCODEGEN_SHA256}  ${ARCHIVE}" | shasum --algorithm 256 --check
mkdir -p "$UNPACK_DIR" "$INSTALL_DIR"
ditto -x -k "$ARCHIVE" "$UNPACK_DIR"
XCODEGEN_ROOT="$UNPACK_DIR/xcodegen"
XCODEGEN_BINARY="$XCODEGEN_ROOT/bin/xcodegen"
XCODEGEN_RESOURCES="$XCODEGEN_ROOT/share/xcodegen/SettingPresets"
test -f "$XCODEGEN_BINARY"
test -d "$XCODEGEN_RESOURCES"
chmod 0755 "$XCODEGEN_BINARY"
mkdir -p "$INSTALL_DIR/bin" "$INSTALL_DIR/share/xcodegen"
cp "$XCODEGEN_BINARY" "$INSTALL_DIR/bin/xcodegen"
cp -R "$XCODEGEN_RESOURCES" "$INSTALL_DIR/share/xcodegen/SettingPresets"
chmod 0755 "$INSTALL_DIR/bin/xcodegen"
test -x "$INSTALL_DIR/bin/xcodegen"
test -d "$INSTALL_DIR/share/xcodegen/SettingPresets"
VERSION_OUTPUT="$("$INSTALL_DIR/bin/xcodegen" --version 2>&1)"
printf '%s\\n' "$VERSION_OUTPUT"
[[ "$VERSION_OUTPUT" == *"$XCODEGEN_VERSION"* ]]
echo "$INSTALL_DIR/bin" >> "$GITHUB_PATH"
export PATH="$INSTALL_DIR/bin:$PATH"
python3 .github/scripts/idle_watchdog.py -- xcodegen generate --spec project.yml
