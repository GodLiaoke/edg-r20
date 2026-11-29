#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/../.." && pwd)"
ipa="${1:-$project_root/dist/ESPOnlyPureTrollLive-DS-v322-no-cover-model-20260819.ipa}"
expected_baseline_hash="58523b659c6ba880db0cf5560370c124cd395df6160d75536bcd35253d3adbc9"
baseline="$project_root/dist/rollback/20260817-v311-pre-ds-refresh-selector/ESPOnlyPureTrollLive-DS-v311-touch-passthrough-20260816.ipa"
ldid_bin="${LDID_BIN:-$project_root/Tools/ldid}"
work_root="$project_root/.work/ESPOnlyPureTrollLive-DS-v322-no-cover-model-20260819/verification"
mkdir -p "$work_root"
extract="$(mktemp -d "$work_root/run.XXXXXX")"

test -f "$ipa"
test -x "$ldid_bin"
unzip -tq "$ipa" >/dev/null
unzip -q "$ipa" -d "$extract"

app="$extract/Payload/ESPOnlyPureTrollLive.app"
binary="$app/ESPOnlyPureTrollLive"
test -f "$binary"
file "$binary" | grep -q 'Mach-O 64-bit executable arm64'

bundle_id="$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist")"
bundle_version="$(plutil -extract CFBundleVersion raw -o - "$app/Info.plist")"
bundle_short_version="$(plutil -extract CFBundleShortVersionString raw -o - "$app/Info.plist")"
bundle_executable="$(plutil -extract CFBundleExecutable raw -o - "$app/Info.plist")"
test "$bundle_id" = "com.cb.esponly.puretroll.live"
test "$bundle_version" = "322"
test "$bundle_short_version" = "3.2.2"
test "$bundle_executable" = "ESPOnlyPureTrollLive"
test "$(plutil -extract MinimumOSVersion raw -o - "$app/Info.plist")" = "14.0"
xcrun vtool -show-build "$binary" | grep -Fq 'minos 14.0'
test -x "$app/$bundle_executable"
test "$(plutil -extract UIFileSharingEnabled raw -o - "$app/Info.plist")" = "true"
test "$(plutil -extract LSSupportsOpeningDocumentsInPlace raw -o - "$app/Info.plist")" = "true"

for resource in \
  AppIcon60x60@2x.png \
  AppIcon76x76@2x~ipad.png \
  AdventureButtonIcon.png \
  BackEnemyIcon.png \
  DeathSound.mp3 \
  HeaderIcon.png \
  HUDFloatingIcon.jpg \
  LootPanelAtlas.png \
  TopStatsIcon.png; do
  test -f "$app/$resource"
done
test ! -d "$app/Models"

runtime_dylibs=(
  libxpf.dylib
  RelaxinLibChoma.dylib
  RelaxinLibXPF.dylib
  RelaxinLibJailbreak.dylib
  RelaxinEngine.dylib
)
for dylib in "${runtime_dylibs[@]}"; do
  test -f "$app/$dylib"
  "$ldid_bin" -e "$app/$dylib" > "$extract/${dylib}.entitlements.plist"
  plutil -lint "$extract/${dylib}.entitlements.plist" >/dev/null
done

test "$(xcrun lipo -archs "$app/RelaxinEngine.dylib")" = "arm64e"
for dylib in "${runtime_dylibs[@]}"; do
  xcrun vtool -show-build "$app/$dylib" | grep -Fq 'minos 14.0'
done
for dylib in libxpf.dylib; do
  xcrun lipo -archs "$app/$dylib" | grep -Eq '(^| )arm64( |$)'
  xcrun lipo -archs "$app/$dylib" | grep -Eq '(^| )arm64e( |$)'
done
for dylib in RelaxinLibChoma.dylib RelaxinLibXPF.dylib RelaxinLibJailbreak.dylib; do
  xcrun lipo -archs "$app/$dylib" | grep -Eq '(^| )arm64( |$)'
  xcrun lipo -archs "$app/$dylib" | grep -Eq '(^| )arm64e( |$)'
done
if xcrun otool -L "$binary" | grep -Eq 'RelaxinLibXPF\.dylib|libxpf\.dylib'; then
  printf 'unexpected eager main binary XPF dependency\n' >&2
  exit 1
fi

for objc_marker in HUDMainApplication HUDMainApplicationDelegate HUDImguiWindow; do
  if ! grep -aFq "$objc_marker" "$binary"; then
    printf 'missing DS HUD class: %s\n' "$objc_marker" >&2
    exit 1
  fi
done
for hud_selector in ImGuiwindow drawingWindow setupNotifications toggleDrawingWindow handleVisibilityToggleNotification; do
  if ! grep -aFq "$hud_selector" "$binary"; then
    printf 'missing DS HUD selector: %s\n' "$hud_selector" >&2
    exit 1
  fi
done

for passthrough_selector in _ignoresHitTest hitTest:withEvent:; do
  if ! grep -aFq "$passthrough_selector" "$binary"; then
    printf 'missing HUD pass-through selector: %s\n' "$passthrough_selector" >&2
    exit 1
  fi
done

for refresh_marker in '%dHz' esp.runtime.targetReadFPS; do
  if ! grep -aFq "$refresh_marker" "$binary"; then
    printf 'missing DS refresh selector marker: %s\n' "$refresh_marker" >&2
    exit 1
  fi
done
settings_header="$project_root/ESPOnlyPureTrollLive/ESP/ESPFeatureSettings.h"
draw_view_source="$project_root/ESPOnlyPureTrollLive/ESP/HUD/DrawGameView.mm"
memory_source="$project_root/ESPOnlyPureTrollLive/ESP/Kernel/PureTrollDSMemory.mm"
kfd_session_source="$project_root/ESPOnlyPureTrollLive/ESP/Kernel/KFDSession.mm"
ds_session_source="$project_root/ESPOnlyPureTrollLive/ESP/Kernel/DSSession.mm"
selector5_source="$project_root/ESPOnlyPureTrollLive/ESP/Kernel/PDSSelector5.mm"
auth_source="$project_root/ESPOnlyPureTrollLive/Sources/SDAuthClient.mm"
auth_hash_script="$project_root/ESPOnlyPureTrollLive/Scripts/macho_auth_hash.py"
launcher_source="$project_root/ESPOnlyPureTrollLive/Sources/LauncherViewController.mm"
source_file="$project_root/ESPOnlyPureTrollLive/ESP/DrawESP.mm"
grep -Fq '纯DS读取 · 无需内核' "$launcher_source"
grep -Fq 'self.activationButton.hidden = authorized;' "$launcher_source"
if grep -Fq '更换激活码' "$launcher_source" || \
   grep -R -Fq 'clearStoredLicense' "$project_root/ESPOnlyPureTrollLive/Sources"; then
  printf 'legacy activation replacement entry detected\n' >&2
  exit 1
fi
for removed_marker in \
  ESPGetCoverVisibleEnabled \
  ESPSetCoverVisibleEnabled \
  ESPGetMapModelStatus \
  JuesheMapOccluder \
  JuesheEnsureMapModelsLoading \
  JuesheCachedMapPointOcclusion \
  JuesheSegmentOcclusion \
  HumanHiddenSkeletonColor \
  AIHiddenSkeletonColor \
  骨骼掩体变色 \
  骨骼掩体遮挡颜色 \
  模型已载入 \
  模型载入中 \
  模型未载入; do
  if grep -R -Fq --exclude-dir=dist "$removed_marker" \
      "$project_root/ESPOnlyPureTrollLive/ESP"; then
    printf 'removed cover/model source marker detected: %s\n' \
      "$removed_marker" >&2
    exit 1
  fi
  if grep -aFq "$removed_marker" "$binary"; then
    printf 'removed cover/model binary marker detected: %s\n' \
      "$removed_marker" >&2
    exit 1
  fi
done
grep -Fq 'int ESPGetTargetReadFPS(void);' "$settings_header"
grep -Fq 'const int readFPSOptions[] = {60, 90, 120};' "$draw_view_source"
grep -Fq 'kHUDMaximumProjectionPredictionSeconds = 0.050' "$draw_view_source"
grep -Fq 'nextEspFrameDeadline' "$draw_view_source"
grep -Fq 'return SDAuthHUDGateIsOpen() &&' "$memory_source"
for kfd_marker in \
  initialise_kernel_info \
  get_kernelcache_path \
  krw_init_landa \
  PPLRW_init \
  libjailbreak_physrw_pte_init \
  libjailbreak_translation_init \
  libjailbreak_IOSurface_primitives_init \
  momentarius_exploit_init; do
  grep -Fq "$kfd_marker" "$kfd_session_source"
done
for selector5_marker in \
  xpc_pipe_create_from_port \
  xpc_pipe_routine_with_flags \
  single-pte-asid-ptr \
  sysinfo \
  PDSSelector5TryInitialize; do
  grep -Fq "$selector5_marker" "$selector5_source"
done
grep -Fq 'DSMemoryTryProcHandoff' "$ds_session_source"
grep -Fq 'iOS 14 selector-4 uses offline offsets; XPF skipped' "$ds_session_source"
grep -Fq 'selector-5 skipped (iOS 14 selector-4 owns runtime)' "$ds_session_source"
grep -Fq 'iOS14:isIOS14' "$ds_session_source"
grep -Fq 'if (version.majorVersion == 14) return false;' "$kfd_session_source"
grep -Fq 'CurrentCPUIsArm64e' "$ds_session_source"
grep -Fq 'engine=arm64e' "$ds_session_source"
grep -Fq 'RTLD_NOW | RTLD_GLOBAL' "$ds_session_source"
grep -Fq 'bool LoadLegacyXPFSupport(void)' "$ds_session_source"
grep -Fq 'bool LoadRelaxinXPFSupport(void)' "$ds_session_source"
grep -Fq 'XPF selected=libxpf route=selector4-kfd' "$ds_session_source"
grep -Fq 'DSSession.selector4-load-xpf' "$ds_session_source"
grep -Fq 'selector-4 failed: legacy libxpf runtime load failed' "$ds_session_source"
grep -Fq 'dlsym(RTLD_DEFAULT, "xpf_start_with_kernel_path")' \
  "$project_root/ESPOnlyPureTrollLive/patchfinder/patchfind.c"
grep -Fq 'translation,physmap,struct,physrw,perfkrw' \
  "$project_root/ESPOnlyPureTrollLive/patchfinder/patchfind.c"
grep -Fq 'xpf.stop();' "$project_root/ESPOnlyPureTrollLive/patchfinder/patchfind.c"
protected_core="$project_root/ESPOnlyPureTrollLive/Protection/SDAuthProtectedCore.c"
grep -Fq 'SDAuthProtectedStringOrigin' \
  "$project_root/ESPOnlyPureTrollLive/Protection/SDAuthProtectedCore.h"
grep -Fq 'SDAuthProtectedRuntimeCheck' "$auth_source"
grep -Fq 'SDAuthProtectedValidateLicenseLength' "$auth_source"
grep -Fq 'SDAuthProtectedValidateTemporalWindow' "$auth_source"
grep -Fq 'SecTrustGetCertificateAtIndex' "$auth_source"
grep -Fq 'SecKeyVerifySignature' "$auth_source"
grep -Fq 'PinnedCertificateDigest' "$auth_source"
grep -Fq 'NormalizedMachOExecutableSHA256' "$auth_source"
grep -Fq 'SDAuthProtectedStringMachODomain' "$auth_source"
grep -Fq 'SDAUTH-MACHO-TEXT-SECTIONS-V1' "$auth_hash_script"
grep -Fq 'const uint8_t hashDomainTerminator = 0;' "$auth_source"
grep -Fq 'CC_SHA256_Update(&context, &hashDomainTerminator' "$auth_source"
grep -Fq 'SignedServerDiagnostic(signedPayload' "$auth_source"
grep -Fq 'SignedServerDiagnostic(signedPayload, @"服务器拒绝了本次验证"), NO' "$auth_source"
auth_binary_sha256="$(/usr/bin/python3 "$auth_hash_script" "$binary")"
test "${#auth_binary_sha256}" -eq 64
grep -Fq 'SDAuthAuthorizeHUDFromEnvironmentBlocking' \
  "$project_root/ESPOnlyPureTrollLive/Sources/main.mm"
grep -Fq 'requestHUDLaunchGrantWithCompletion' "$launcher_source"
grep -Fq 'SDAuthHUDGateIsOpen() || !buffer' "$memory_source"
grep -Fq 'SDAuthHUDGateIsOpen() &&' "$source_file"
grep -Fq 'com.cb.esponly.runtime.auth-ready' \
  "$project_root/ESPOnlyPureTrollLive/Sources/main.mm" "$launcher_source"
if grep -Fq '__SIGNING_PUBLIC_KEY_X963_BASE64__' "$auth_source" || \
   grep -Fq '__TLS_CERTIFICATE_SHA256_HEX__' "$auth_source"; then
  printf 'unresolved auth deployment placeholder detected\n' >&2
  exit 1
fi
for protected_plaintext in \
  '107.151.233.149' \
  '19089' \
  '/v1/activate' \
  '/v1/hud/grant' \
  '/v1/hud/authorize' \
  '/v1/hud/heartbeat' \
  'SJZ_HUD_GRANT' \
  'SJZ_HUD_DEVICE' \
  'SJZ_HUD_PARENT_PID' \
  'license-code' \
  'X-Client-Audience' \
  'SDAUTH-MACHO-TEXT-SECTIONS-V1'; do
  if grep -aFq "$protected_plaintext" "$binary"; then
    printf 'protected auth plaintext detected: %s\n' "$protected_plaintext" >&2
    exit 1
  fi
done
grep -Fq 'static const SDAuthProtectedEntry kEntries[]' "$protected_core"
hud_window_source="$project_root/ESPOnlyPureTrollLive/ESP/HUD/HUDWindow.mm"
grep -Fq -- '- (BOOL)_ignoresHitTest { return YES; }' "$hud_window_source"
grep -Fq 'return nil;' "$hud_window_source"
grep -Fq 'HUDTouchBridgeStart();' \
  "$project_root/ESPOnlyPureTrollLive/Sources/main.mm"
grep -Fq 'HUDImGuiSubmitTouch(' \
  "$project_root/ESPOnlyPureTrollLive/Sources/HUDTouchBridge.mm"
for readiness_marker in \
  com.cb.esponly.runtime.auth-ready \
  com.cb.esponly.runtime.ds-ready \
  com.cb.esponly.runtime.render-ready \
  com.cb.esponly.runtime.ready \
  com.cz.esp.runtime.visible-state; do
  if ! grep -aFq "$readiness_marker" "$binary"; then
    printf 'missing HUD readiness marker: %s\n' "$readiness_marker" >&2
    exit 1
  fi
done

diagnostic_markers='DSDiagnostics|esp-hud-startup\.log|esp-pure-troll\.log|esp-pure-troll\.last-step|startup diagnostics|复制诊断日志'
if grep -aEiq "$diagnostic_markers" "$binary"; then
  printf 'diagnostic marker detected in binary\n' >&2
  exit 1
fi
if xcrun nm -g "$binary" | grep -Eq 'DSDiagnostics'; then
  printf 'diagnostic symbol detected in binary\n' >&2
  exit 1
fi
if unzip -Z1 "$ipa" | grep -Eiq '(esp-hud-startup|esp-pure-troll).*\.(log|last-step)$'; then
  printf 'diagnostic file detected in archive\n' >&2
  exit 1
fi

offsets_file="$project_root/ESPOnlyPureTrollLive/ESP/DeltaForceOffsets.h"
container_table="$project_root/ESPOnlyPureTrollLive/ESP/DeltaForceContainerTable.h"
grep -Fq 'const float barWidth = 96.0f * scale;' "$source_file"
if grep -Fq 'boxWidth * 1.40f' "$source_file"; then
  printf 'distance-scaled health bar width detected in source\n' >&2
  exit 1
fi
grep -Fq 'segment < 3' "$source_file"
grep -Fq 'separatorX' "$source_file"
grep -Fq 'JuesheContainerClassForActor' "$source_file"
grep -Fq 'JuesheReadContainerActor' "$source_file"
grep -Fq 'JuesheDrawContainer' "$source_file"
grep -Fq 'gEspLootDistanceMeters{100}' "$source_file"
grep -Fq 'existing.opened = existing.opened || incoming.opened;' "$source_file"
grep -Fq 'const bool containerOwnerWorker = workerIndex == 0;' "$source_file"
grep -Fq 'PlayerNameBuffer = 0x2520' "$offsets_file"
grep -Fq 'bLooted = 0x2678' "$offsets_file"
grep -Fq 'bHasOpened = 0x2384' "$offsets_file"
grep -Fq 'bFirstOpened = 0x1090' "$offsets_file"
grep -Fq 'LastLootingPlayer = 0x2058' "$offsets_file"
grep -Fq 'SearchDonePlayers = 0x20D8' "$offsets_file"
grep -Fq 'constexpr uint64_t Actors                = 0x98;' "$offsets_file"
grep -Fq 'constexpr uint64_t Levels          = 0x158;' "$offsets_file"
grep -Fq 'constexpr uint64_t ActorCluster = 0xC8;' "$offsets_file"
grep -Fq 'case DFMOffsets::UObjectIndex::InventoryPickupDeadBodyClass:' "$source_file"
grep -Fq 'case DFMOffsets::UObjectIndex::InventoryPickupContainerClass:' "$source_file"
grep -Fq 'JuesheSupplementalContainerActors' "$source_file"
grep -Fq 'actorCluster + DFMOffsets::ULevelActorContainer::Actors' "$source_file"
grep -Fq 'cache.nextRefresh = std::isfinite(now) ? now + 2.0 : 0.0;' "$source_file"
grep -Fq 'DeltaForceContainerType::DeathBox' "$container_table"
grep -Fq 'HUDDrawContainerSettings' "$draw_view_source"
grep -Fq 'ESPSetContainerTypeMask' "$draw_view_source"
grep -Fq 'case 2100654122: return "\xE8\xB5\x9B\xE4\xBC\x8A\xE5\xBE\xB7";' "$source_file"
grep -Fq 'case 2100654125: return "\xE8\x9D\xB6";' "$source_file"
grep -Fq 'case 2100654126: return "\xE5\x9B\x9E\xE5\x93\x8D";' "$source_file"
grep -Fq 'case 2100654127: return "\xE6\xB6\xB2\xE6\xB0\xAE";' "$source_file"
for legacy_death_box_marker in \
  'JuesheDrawDeathBox' \
  'showDeathBox' \
  'drawDeathBox' \
  'gJuesheDeathBoxNameCache' \
  'kJuesheDeathBoxNameKeepSeconds' \
  'DeathBoxNamePointer'; do
  if grep -Fq "$legacy_death_box_marker" "$source_file" "$offsets_file"; then
    printf 'legacy health-to-death-box path detected: %s\n' \
      "$legacy_death_box_marker" >&2
    exit 1
  fi
done
grep -Fq 'only an InventoryPickup_DeadBody actor below can produce a box marker' \
  "$source_file"
grep -Fq 'const bool isDeadCharacter' "$source_file"
grep -Fq 'JuesheDeathBoxNamesShareBody' "$source_file"

entitlements="$extract/embedded-entitlements.plist"
"$ldid_bin" -e "$binary" > "$entitlements"
plutil -lint "$entitlements" >/dev/null
/usr/bin/python3 - "$entitlements" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "rb") as handle:
    entitlements = plistlib.load(handle)

required = (
    "platform-application",
    "task_for_pid-allow",
    "proc_info-allow",
    "run-unsigned-code",
    "com.apple.private.persona-mgmt",
    "com.apple.private.security.no-container",
    "com.apple.private.security.no-sandbox",
)
missing = [key for key in required if entitlements.get(key) is not True]
if missing:
    raise SystemExit("missing true entitlements: " + ", ".join(missing))

required_gpu_clients = {
    "IOSurfaceRootUserClient",
    "AGXDeviceUserClient",
    "AGXCommandQueue",
    "IOGPUDeviceUserClient",
}
gpu_clients = set(entitlements.get(
    "com.apple.security.iokit-user-client-class", ()))
missing_gpu = sorted(required_gpu_clients - gpu_clients)
if missing_gpu:
    raise SystemExit("missing GPU user clients: " + ", ".join(missing_gpu))

required_gpu_exceptions = {
    "AGXDeviceUserClient",
    "AGXCommandQueue",
    "IOSurfaceRootUserClient",
}
gpu_exceptions = set(entitlements.get(
    "com.apple.security.exception.iokit-user-client-class", ()))
missing_gpu_exceptions = sorted(required_gpu_exceptions - gpu_exceptions)
if missing_gpu_exceptions:
    raise SystemExit(
        "missing GPU user-client exceptions: " +
        ", ".join(missing_gpu_exceptions))
if entitlements.get("application-identifier") != "com.cb.esponly.puretroll.live":
    raise SystemExit("application-identifier mismatch")
if "com.cb.esponly.puretroll.live" not in set(
        entitlements.get("keychain-access-groups", ())):
    raise SystemExit("missing activation keychain access group")
print("entitlements=PASS")
print("gpu_entitlements=PASS")
print("auth_keychain_entitlements=PASS")
PY

if test -f "$baseline"; then
  baseline_hash="$(shasum -a 256 "$baseline" | awk '{print $1}')"
  test "$baseline_hash" = "$expected_baseline_hash"
else
  # The standalone source package intentionally excludes historical IPA
  # artifacts. Keep verification self-contained when that optional baseline
  # is not present after extracting the package on another Mac.
  baseline_hash="not-included-in-source-package"
fi

printf 'archive=PASS\n'
printf 'architecture=arm64\n'
printf 'bundle_id=%s\n' "$bundle_id"
printf 'bundle_version=%s\n' "$bundle_version"
printf 'bundle_short_version=%s\n' "$bundle_short_version"
printf 'bundle_executable=%s\n' "$bundle_executable"
printf 'runtime_dylibs=libxpf+RelaxinLibChoma+RelaxinLibXPF+RelaxinLibJailbreak+RelaxinEngine\n'
printf 'runtime_dylib_signatures=PASS\n'
printf 'relaxin_engine_architecture=arm64e\n'
printf 'minimum_os=iOS14.0\n'
printf 'selector4_ios14=offline_offsets+IOSurface_no_XPF_dlopen\n'
printf 'runtime_dylib_package_minos=iOS14.0\n'
printf 'main_binary_xpf_dependency=runtime_dlopen+dlsym\n'
printf 'hud_ready_gate=PASS\n'
printf 'diagnostics_removed=PASS\n'
printf 'fixed_segmented_health_style=PASS\n'
printf 'precise_container_class_chain=PASS\n'
printf 'death_box_offsets_and_open_state=PASS\n'
printf 'container_class_internal_index=PASS\n'
printf 'container_actor_sources=persistent_native+world_levels+actor_clusters\n'
printf 'container_discovery_cache=2s\n'
printf 'container_runtime_dedup=PASS\n'
printf 'container_ui_diagnostics_removed=PASS\n'
printf 'loot_default_distance=100m\n'
printf 'container_tab_and_type_mask=PASS\n'
printf 'operator_table_4122_4125_4126_4127=PASS\n'
printf 'file_sharing=PASS\n'
printf 'resources=PASS\n'
ipa_bytes="$(stat -f %z "$ipa")"
test "$ipa_bytes" -ge 4000000
test "$ipa_bytes" -le 16000000
printf 'ipa_size_bytes=%s\n' "$ipa_bytes"
printf 'ds_selector4=kfd+kernelcache+translation+pte+physrw+local_proc_handoff\n'
printf 'ds_selector5=jb_xpc+single_pte+sysinfo+physrw\n'
printf 'ds_relaxin=arm64e_only+bundled_engine\n'
printf 'ds_hud_classes=HUDMainApplication+HUDMainApplicationDelegate+HUDImguiWindow\n'
printf 'hud_touch_routing=HUDImguiWindow_hitTest_nil+HUDTouchBridgeStart+HUDImGuiSubmitTouch\n'
printf 'ds_refresh_selector=60Hz+90Hz+120Hz\n'
printf 'read_scheduler=absolute_deadline_no_90_to_60_quantization\n'
printf 'target_address_validation=O(1)_DS_range_check\n'
printf 'launcher_auth=server_signed_device_bound\n'
printf 'hud_auth=one_time_grant+independent_authorize+heartbeat\n'
printf 'auth_transport=https_certificate_pin\n'
printf 'auth_response_signature=ECDSA_P256_SHA256\n'
printf 'auth_binary_sha256=%s\n' "$auth_binary_sha256"
printf 'auth_hash_scope=stable_file_backed___TEXT_sections_v1\n'
printf 'auth_endpoint=runtime_protected\n'
printf 'auth_plaintext_scan=PASS\n'
printf 'projection_prediction=adaptive_up_to_50ms\n'
printf 'baseline_sha256=%s\n' "$baseline_hash"
shasum -a 256 "$binary"
shasum -a 256 "$ipa"
printf 'VERIFY_IPA=PASS\n'
