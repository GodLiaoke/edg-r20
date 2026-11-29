#!/bin/bash
set -euo pipefail

# Stable mixed build profile:
#   * SDAuthProtectedCore.c: DeClang/OLLVM frontend followed by Hikari
#     string/constant/basic-block protection (safe profile 3).
#   * Objective-C/Objective-C++, UIKit, HUD, touch and DS reader units:
#     Apple Clang Release lowering, preserving the existing runtime ABI.
#
# The protected core contains only runtime-decoded protocol material.  The
# signing key stays server-side; this build never packages server credentials.

project_root="$(cd "$(dirname "$0")/../.." && pwd)"
output="${1:-$project_root/dist/ESPOnlyPureTrollLive-DS-v322-auth-obfuscated.ipa}"
work_root="${WORK_ROOT:-$project_root/.work/ESPOnlyPureTrollLive-DS-v322-auth-obfuscated/PackageBuild}"
audit_log="$work_root/compiler-audit.log"
hikari_log_dir="$work_root/hikari-logs"

mkdir -p "$work_root" "$hikari_log_dir" "$(dirname "$output")"

export SJZ_OBFUSCATED_BUILD=1
export SJZ_DUAL_ACTIVATION=1
export SJZ_ACTIVATION_SAFE=3
export SJZ_COMPILER_AUDIT_LOG="$audit_log"
export SJZ_HIKARI_LOG_DIR="$hikari_log_dir"
export WORK_ROOT="$work_root"

bash "$project_root/ESPOnlyPureTrollLive/Scripts/build_ipa.sh" "$output"

test -s "$audit_log"
grep -Fq 'SDAuthProtectedCore.c' "$audit_log"
grep -Eq 'hikari|ollvm' "$audit_log"

printf 'obfuscation_profile=declang-ollvm+hikari-selective\n'
printf 'compiler_audit=%s\n' "$audit_log"
printf 'hikari_logs=%s\n' "$hikari_log_dir"
printf 'ipa=%s\n' "$output"
