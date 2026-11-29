#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PROJECT="$ROOT/ESPOnlyPureTrollLive.xcodeproj"
SCHEME="ESPOnlyPureTrollLive"
DERIVED="$ROOT/BuildArtifacts/DS-Lifecycle-v2/DerivedData"
PRODUCT="$DERIVED/Build/Products/Release-iphoneos/ESPOnlyPureTrollLive.app"
STAGE="$ROOT/BuildArtifacts/DS-Lifecycle-v2/Package"
IPA="$ROOT/BuildArtifacts/ESPOnlyPureTrollLive-DS-Lifecycle-v2.ipa"
ENTITLEMENTS="$ROOT/ESPOnlyPureTrollLive/entitlements.plist"
LDID="$ROOT/Tools/ldid"

[ -x "$LDID" ] || { echo "missing ldid: $LDID" >&2; exit 1; }
rm_stage() {
  if [ ! -d "$STAGE" ]; then
    return 0
  fi
  /usr/bin/python3 - "$STAGE" <<'PY'
from pathlib import Path
import shutil, sys
shutil.rmtree(Path(sys.argv[1]))
PY
}
rm_stage
/usr/bin/python3 - "$DERIVED" <<'PY'
from pathlib import Path
import shutil, sys
path = Path(sys.argv[1])
if path.exists():
    shutil.rmtree(path)
PY

xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
  build

[ -d "$PRODUCT" ] || { echo "missing app product: $PRODUCT" >&2; exit 1; }
mkdir -p "$STAGE/Payload"
cp -R "$PRODUCT" "$STAGE/Payload/"
APP="$STAGE/Payload/ESPOnlyPureTrollLive.app"

# These runtime libraries are resolved through NSBundle + dlopen, so place all
# five at the app root even though they are not linked by the Xcode target.
for dylib in RelaxinEngine RelaxinLibChoma RelaxinLibJailbreak RelaxinLibXPF libxpf; do
  cp "$ROOT/ESPOnlyPureTrollLive/External/$dylib.dylib" "$APP/$dylib.dylib"
  "$LDID" -S "$APP/$dylib.dylib"
done

# Preserve the HUD assets required by the runtime without depending on an
# external writable location after installation.
# Include the app-icon slices as well as the runtime HUD assets.  The plist
# advertises AppIcon60x60/AppIcon76x76; omitting the @2x files leaves a valid
# IPA with no SpringBoard icon after TrollStore installation.
cp "$ROOT"/ESPOnlyPureTrollLive/Resources/{AdventureButtonIcon.png,AppIcon60x60@2x.png,AppIcon76x76@2x~ipad.png,BackEnemyIcon.png,DeathSound.mp3,HeaderIcon.png,HUDFloatingIcon.jpg,LootPanelAtlas.png,TopStatsIcon.png} "$APP/"

/usr/bin/xcrun strip -S -x "$APP/ESPOnlyPureTrollLive"
"$LDID" -S"$ENTITLEMENTS" "$APP/ESPOnlyPureTrollLive"
"$LDID" -e "$APP/ESPOnlyPureTrollLive" > "$STAGE/embedded-entitlements.plist"
/usr/libexec/PlistBuddy -c 'Print' "$STAGE/embedded-entitlements.plist" >/dev/null

/usr/bin/python3 - "$APP" <<'PY'
from pathlib import Path
import sys
app = Path(sys.argv[1])
required = [
    'ESPOnlyPureTrollLive',
    'RelaxinEngine.dylib',
    'RelaxinLibChoma.dylib',
    'RelaxinLibJailbreak.dylib',
    'RelaxinLibXPF.dylib',
    'libxpf.dylib',
    'LootPanelAtlas.png',
]
missing = [name for name in required if not (app / name).is_file()]
if missing:
    raise SystemExit(f'missing packaged files: {missing}')
print('package-manifest=pass')
PY

/usr/bin/python3 - "$IPA" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
if path.exists():
    path.unlink()
PY
(
  cd "$STAGE"
  /usr/bin/zip -qry "$IPA" Payload
)
/usr/bin/shasum -a 256 "$IPA" | tee "$IPA.sha256"
echo "IPA=$IPA"
