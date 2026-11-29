#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/../.." && pwd)"
project="$project_root/ESPOnlyPureTrollLive.xcodeproj"
target="ESPOnlyPureTrollLive"
source_root="$project_root/ESPOnlyPureTrollLive"
work_root="${WORK_ROOT:-$project_root/.work/ESPOnlyPureTrollLive-DS-v322-no-cover-model-20260819/PackageBuild}"
products="$work_root/Products"
intermediates="$work_root/Intermediates"
output="${1:-$project_root/dist/ESPOnlyPureTrollLive-DS-KFD-selector45.ipa}"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
xpc_header="$sdk/usr/include/xpc/xpc.h"
if [ ! -f "$xpc_header" ]; then
  echo "iPhoneOS SDK XPC header not found: $xpc_header" >&2
  echo "Install/select Xcode with an iPhoneOS SDK, then retry (xcode-select -p)." >&2
  exit 1
fi
ldid_bin="${LDID_BIN:-$project_root/Tools/ldid}"
build_home="$work_root/home"
module_cache="$work_root/ModuleCache.noindex"
host_home="${HOME:-/Users/caibai}"

mkdir -p "$products" "$intermediates" "$(dirname "$output")" \
  "$build_home/Library/Caches" "$build_home/Library/Developer/Xcode/DerivedData" \
  "$module_cache"

# Keep every writable Xcode/Clang cache inside the reproducible workspace.
# This also makes command-line builds work when the host user Library is
# read-only to the build process.
export HOME="$build_home"
export CFFIXED_USER_HOME="$build_home"
export CLANG_MODULE_CACHE_PATH="$module_cache"
export SWIFT_MODULECACHE_PATH="$module_cache"

if [ "${SJZ_OBFUSCATED_BUILD:-0}" = "1" ]; then
  # build_ipa.sh uses an isolated HOME.  Provide the DeClang configuration in
  # that HOME explicitly so the obfuscated profile is deterministic and does
  # not depend on a developer machine's global compiler settings.
  mkdir -p "$build_home/.DeClang"
  cp "$project_root/Tools/DeClang/config.auth-core.json" \
     "$build_home/.DeClang/config.json"
  export SJZ_DECLANG_CLANG="${SJZ_DECLANG_CLANG:-$host_home/.DeClang/compiler/bin/clang}"
  export SJZ_DECLANG_CLANGXX="${SJZ_DECLANG_CLANGXX:-$host_home/.DeClang/compiler/bin/clang++}"
  export SJZ_HIKARI_CLANG="${SJZ_HIKARI_CLANG:-$host_home/.Hikari/Toolchains/Hikari_LLVM16.0.0.xctoolchain/usr/bin/clang}"
fi

# The default build remains Apple-Clang for reproducibility.  The dedicated
# obfuscated entry point sets SJZ_OBFUSCATED_BUILD=1; in that mode Xcode uses
# the repository wrapper, which routes only SDAuthProtectedCore.c through the
# DeClang/OLLVM -> Hikari pipeline and leaves UIKit/HUD/DS translation units on
# Apple's ABI-compatible compiler.
compiler_settings=()
if [ "${SJZ_OBFUSCATED_BUILD:-0}" = "1" ]; then
  compiler_settings+=(
    "CC=$project_root/Tools/HikariDeClang/clang"
    "CXX=$project_root/Tools/HikariDeClang/clang++"
  )
fi

build_args=(
  -project "$project"
  -target "$target"
  -configuration Release
  -sdk "$sdk"
  CODE_SIGNING_ALLOWED=NO
  CODE_SIGNING_REQUIRED=NO
  ARCHS=arm64
  SUPPORTED_PLATFORMS=iphoneos
  ONLY_ACTIVE_ARCH=NO
  CACHE_ROOT="$work_root/Caches"
  MODULE_CACHE_DIR="$module_cache"
  CLANG_MODULE_CACHE_PATH="$module_cache"
  COMPILER_INDEX_STORE_ENABLE=NO
  SYMROOT="$products"
  OBJROOT="$intermediates"
  build
)
if [ "${#compiler_settings[@]}" -gt 0 ]; then
  build_args=(
    -project "$project"
    -target "$target"
    -configuration Release
    -sdk "$sdk"
    CODE_SIGNING_ALLOWED=NO
    CODE_SIGNING_REQUIRED=NO
    ARCHS=arm64
    SUPPORTED_PLATFORMS=iphoneos
    ONLY_ACTIVE_ARCH=NO
    CACHE_ROOT="$work_root/Caches"
    MODULE_CACHE_DIR="$module_cache"
    CLANG_MODULE_CACHE_PATH="$module_cache"
    COMPILER_INDEX_STORE_ENABLE=NO
    "${compiler_settings[@]}"
    SYMROOT="$products"
    OBJROOT="$intermediates"
    build
  )
fi
xcodebuild "${build_args[@]}"

built_app="$products/Release-iphoneos/$target.app"
test -f "$built_app/$target"
test -x "$ldid_bin"

stage="$(mktemp -d "$work_root/package.XXXXXX")"
package_app="$stage/Payload/$target.app"
mkdir -p "$stage/Payload"
ditto "$built_app" "$package_app"
ditto "$source_root/Resources" "$package_app"

# RelaxinEngine is loaded lazily by the 16.5.1-17.3.1 route.  The other
# three images must be adjacent to it because their Mach-O load commands use
# @loader_path / @executable_path rather than Frameworks/.
runtime_dylibs=(
  # selector-4/KFD (iOS 14.0–16.5.0): original KFD-compatible XPF.
  libxpf.dylib
  # Relaxin route (iOS 16.5.1–17.3.1): dedicated XPF/Choma pair.
  RelaxinLibChoma.dylib
  RelaxinLibXPF.dylib
  RelaxinLibJailbreak.dylib
  RelaxinEngine.dylib
)
for dylib in "${runtime_dylibs[@]}"; do
  test -f "$source_root/External/$dylib"
  ditto "$source_root/External/$dylib" "$package_app/$dylib"
done

# All payload images are staged with a 14.0 deployment marker so package
# installation and the launcher itself remain valid on iOS 14.  The runtime
# router still never dlopens Relaxin on iOS 14 and never selects XPF there;
# this changes only Mach-O compatibility metadata on the copied payloads.
for dylib in "${runtime_dylibs[@]}"; do
  patched_dylib="$stage/${dylib%.dylib}.ios14.dylib"
  xcrun vtool -set-build-version ios 14.0 26.5 -replace \
    -output "$patched_dylib" "$package_app/$dylib"
  ditto "$patched_dylib" "$package_app/$dylib"
done

# Sign dependent libraries before the executable.  ldid preserves each
# library's universal slices while adding the TrollStore entitlement blob.
for dylib in "${runtime_dylibs[@]}"; do
  "$ldid_bin" -S"$source_root/entitlements.plist" "$package_app/$dylib"
done
"$ldid_bin" -S"$source_root/entitlements.plist" "$package_app/$target"
"$ldid_bin" -e "$package_app/$target" > "$stage/embedded-entitlements.plist"
plutil -lint "$stage/embedded-entitlements.plist" >/dev/null
auth_binary_sha256="$(/usr/bin/python3 \
  "$source_root/Scripts/macho_auth_hash.py" "$package_app/$target")"
test "${#auth_binary_sha256}" -eq 64

tmp_output="$stage/$target.ipa"
(cd "$stage" && /usr/bin/zip -qry "$tmp_output" Payload -x '*.DS_Store')
mv -f "$tmp_output" "$output"

printf 'built_app=%s\n' "$built_app"
printf 'package_app=%s\n' "$package_app"
printf 'embedded_entitlements=%s\n' "$stage/embedded-entitlements.plist"
shasum -a 256 "$package_app/$target"
printf 'auth_binary_sha256=%s\n' "$auth_binary_sha256"
shasum -a 256 "$output"
printf 'ipa=%s\n' "$output"
