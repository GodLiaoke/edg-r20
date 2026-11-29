#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
project="$root/Application/Dopamine.xcodeproj"
derived="${HIKARI20_DERIVED_DATA:-$root/Build/r20-transport-derived}"
audit="$root/Build/r20-transport-compiler-audit.log"
build_log="$root/Build/r20-transport-build.log"
ipa="${1:-$root/樱-R20-Transport.ipa}"
compiler_root="$root/Tools/Hikari20"
toolchain="${HIKARI20_TOOLCHAIN:-/Users/caibai/.Hikari/Toolchains/Hikari_LLVM20.1.5.xctoolchain}"

mkdir -p "$root/Build" "$(dirname "$ipa")"
: > "$build_log"
if [[ "${HIKARI20_INCREMENTAL:-0}" == "1" ]]; then
  touch "$audit"
  build_actions=(build)
else
  : > "$audit"
  build_actions=(clean build)
fi

version="$($toolchain/usr/bin/clang --version 2>/dev/null || true)"
if [[ "$version" != *'clang version 20.1.5'* || "$version" != *'dfb9a48616df758fae88acf7fc426b9b208ba30d'* ]]; then
  printf 'unexpected Hikari compiler identity:\n%s\n' "$version" >&2
  exit 69
fi

HIKARI20_TOOLCHAIN="$toolchain" "$compiler_root/run_probes.sh" "$root/Build/hikari20-probes" >> "$build_log" 2>&1

export HIKARI20_TOOLCHAIN="$toolchain"
export HIKARI20_AUDIT_LOG="$audit"
export HIKARI20_PROJECT_ROOT="$root"
xcodebuild \
  -project "$project" \
  -scheme Dopamine \
  -configuration Release \
  -sdk iphoneos \
  -arch arm64 \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  ONLY_ACTIVE_ARCH=YES \
  CLANG_ENABLE_MODULES=NO \
  COMPILER_INDEX_STORE_ENABLE=NO \
  'OTHER_LDFLAGS=$(inherited) -framework IOSurface -framework UIKit -framework CoreGraphics -framework CoreImage -framework ImageIO -framework LocalAuthentication -framework Photos' \
  CC="$compiler_root/clang" \
  CXX="$compiler_root/clang++" \
  -derivedDataPath "$derived" \
  "${build_actions[@]}" >> "$build_log" 2>&1

app="$derived/Build/Products/Release-iphoneos/SakuraRuntime.app"
binary="$app/SakuraRuntime"
test -f "$binary"
test -s "$audit"

compile_count="$(wc -l < "$audit" | tr -d ' ')"
for suffix in '.c' '.m' '.mm' '.cpp'; do
  grep -Fq "${suffix}" "$audit"
done
grep -Fq 'profile=hikari+allobf+constenc modules=off' "$audit"
heavy_profile_regex='source=.*/Protection/ProtectedCStrings\.c$'
if grep -F 'profile=hikari+allobf+constenc' "$audit" | \
   grep -Ev "$heavy_profile_regex" >/dev/null; then
  printf 'the heavy Hikari profile escaped the approved security translation units\n' >&2
  exit 1
fi
if grep -F 'profile=hikari+all-minus-fco+constenc' "$audit" | \
   grep -Ev 'source=.*/(LauncherViewController\.mm|DONavigationController\.m)$' >/dev/null; then
  printf 'the FCO compatibility profile escaped its approved translation units\n' >&2
  exit 1
fi
for fco_compat_source in LauncherViewController.mm DONavigationController.m; do
  if ! grep -F 'profile=hikari+all-minus-fco+constenc' "$audit" | \
       grep -F "/$fco_compat_source" >/dev/null; then
    printf 'the approved FCO compatibility profile was not used for %s\n' \
      "$fco_compat_source" >&2
    exit 1
  fi
done
heavy_sources=(
  Protection/ProtectedCStrings.c
)
for heavy_source in "${heavy_sources[@]}"; do
  if ! grep -F 'profile=hikari+allobf+constenc' "$audit" | \
       grep -F "/$heavy_source" >/dev/null; then
    printf 'the heavy Hikari profile was not used for %s\n' "$heavy_source" >&2
    exit 1
  fi
done
runtime_core_regex='source=.*/(Sources/main\.mm|ESP/(DrawESP\.mm|NativeAimAssist\.cpp|Kernel/(DopamineMemory|DopamineSession)\.mm))$'
if grep -F 'profile=hikari+runtime-core+constenc' "$audit" | \
   grep -Ev "$runtime_core_regex" >/dev/null; then
  printf 'the runtime-core profile escaped the approved hot-path translation units\n' >&2
  exit 1
fi
runtime_core_sources=(
  Sources/main.mm
  ESP/DrawESP.mm
  ESP/NativeAimAssist.cpp
  ESP/Kernel/DopamineMemory.mm
  ESP/Kernel/DopamineSession.mm
)
for core_source in "${runtime_core_sources[@]}"; do
  if ! grep -F 'profile=hikari+runtime-core+constenc' "$audit" | \
       grep -F "/$core_source" >/dev/null; then
    printf 'the runtime-core Hikari profile was not used for %s\n' "$core_source" >&2
    exit 1
  fi
done

SAKURA_LDID="${SAKURA_LDID:-$root/../Tools/ldid}" \
  python3 "$root/Tools/package_ipa.py" "$app" "$ipa" >> "$build_log" 2>&1
unzip -tq "$ipa" >> "$build_log"

binary_sha="$(shasum -a 256 "$binary" | awk '{print $1}')"
ipa_sha="$(shasum -a 256 "$ipa" | awk '{print $1}')"
printf 'HIKARI20 R20 TRANSPORT BUILD PASS\n'
printf 'compiler=clang 20.1.5 dfb9a48616df758fae88acf7fc426b9b208ba30d\n'
printf 'profile=selective-core-hikari20 modules=off\n'
printf 'translation_units=%s\n' "$compile_count"
printf 'binary_sha256=%s\n' "$binary_sha"
printf 'ipa_sha256=%s\n' "$ipa_sha"
printf 'audit=%s\n' "$audit"
printf 'build_log=%s\n' "$build_log"
printf 'ipa=%s\n' "$ipa"
