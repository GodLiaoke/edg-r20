#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DIFF_FILE="$WORKSPACE_DIR/Sakura-R19-to-R20.patch"
TARGET_INPUT="${1:?usage: ROLLBACK.sh /absolute/path/to/Sakura-R20-copy}"

if [[ "$TARGET_INPUT" != /* || ! -d "$TARGET_INPUT" ]]; then
  print -u2 "target must be an existing absolute directory"
  exit 2
fi
if [[ ! -f "$TARGET_INPUT/Application/Dopamine/Info.plist" ]]; then
  print -u2 "target is not a Sakura source tree"
  exit 2
fi
if [[ ! -f "$DIFF_FILE" ]]; then
  print -u2 "missing rollback patch: $DIFF_FILE"
  exit 2
fi

TARGET="$(cd "$TARGET_INPUT" && pwd)"
if [[ "$TARGET" == "$SCRIPT_DIR" ]]; then
  print -u2 "refusing to alter the formal R20 delivery; pass a copy"
  exit 2
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="${TARGET}.r20-backup-${STAMP}"
ditto "$TARGET" "$BACKUP"
patch -R -p1 -d "$TARGET" < "$DIFF_FILE"
for generated_tool in sanitize_transport_app.py build_qq_carrier.py; do
  generated_path="$TARGET/Tools/$generated_tool"
  if [[ -f "$generated_path" && ! -s "$generated_path" ]]; then
    rm -f "$generated_path"
  fi
done

INFO="$TARGET/Application/Dopamine/Info.plist"
VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "$INFO")"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw -o - "$INFO")"
BUILD_ID="$(plutil -extract SakuraBuild raw -o - "$INFO")"
PROJECT="$TARGET/Application/Dopamine.xcodeproj/project.pbxproj"
ENTITLEMENTS="$TARGET/Application/Dopamine/Dopamine.entitlements"

if [[ "$VERSION" != "3.3.15" || "$BUILD_NUMBER" != "345" ||
      "$BUILD_ID" != "sakura-hanabi-roothide-r19-hikari20-selective-core" ]]; then
  print -u2 "rollback identity verification failed"
  exit 3
fi
if ! grep -q 'EXECUTABLE_NAME" = "ESPOnlyPureTrollLive"' "$PROJECT" ||
   ! grep -q 'PRODUCT_BUNDLE_IDENTIFIER" = "com.cb.esponly.puretroll.live"' "$PROJECT" ||
   ! grep -q '<string>com.cb.esponly.puretroll.live</string>' "$ENTITLEMENTS"; then
  print -u2 "rollback project identity verification failed"
  exit 3
fi
for generated_tool in sanitize_transport_app.py build_qq_carrier.py; do
  if [[ -e "$TARGET/Tools/$generated_tool" ]]; then
    print -u2 "rollback did not remove $generated_tool"
    exit 3
  fi
done

print "ROLLBACK PASS"
print "TARGET=$TARGET"
print "BACKUP=$BACKUP"
print "RESTORED_VERSION=$VERSION ($BUILD_NUMBER)"
print "RESTORED_BUILD=$BUILD_ID"
print "RESTORED_BUNDLE=com.cb.esponly.puretroll.live"
print "RESTORED_EXECUTABLE=ESPOnlyPureTrollLive"
