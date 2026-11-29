#!/usr/bin/env python3
"""CI preflight: verify every build input this repository needs exists.

Runs before xcodebuild so a missing file fails fast with a readable list
instead of a buried "Build input file cannot be found" line.

Usage: python3 Tools/ci_preflight.py [--after-deps]
--after-deps additionally requires the upstream-staged artifacts that
Tools/prepare_dependencies.py produces (they are not committed).
"""

from __future__ import annotations

import plistlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AFTER_DEPS = "--after-deps" in sys.argv

BASE_REQUIRED = [
    "Application/Dopamine.xcodeproj/project.pbxproj",
    "Application/Dopamine/Info.plist",
    "Application/Dopamine/Dopamine.entitlements",
    "Application/Dopamine/Resources/Dopamine.roothide",
    "Application/Dopamine/Resources/launchctl_1_1.2.0_iphoneos-arm64.deb",
    "Application/Dopamine/Resources/launchctl_1_1.2.0_iphoneos-arm64e.deb",
    "Application/Dopamine/Jailbreak/DOSakuraBootstrapPolicy.h",
    "Application/Dopamine/Exploits/kfd/kfd.m",
    "Application/Dopamine/Exploits/kfd/kfd.h",
    "Application/Dopamine/Exploits/kfd/Exploit/libkfd.h",
    "Application/Dopamine/Exploits/kfd/Exploit/libkfd/puaf.h",
    "Application/Dopamine/Exploits/Titan/Titan.m",
    "Application/Dopamine/Exploits/dmaFail/dmaFail.c",
    "Application/Dopamine/Exploits/badRecovery/badRecovery.m",
    "Application/Dopamine/Exploits/DarkSword/DarkSword.m",
    "Application/Dopamine/Exploits/weightBufs/weightBufs.m",
    "Application/Dopamine/Exploits/multicast_bytecopy/multicast_bytecopy.m",
    "Application/Dopamine/Exploits/momentarius/momentarius.c",
    "Application/Dopamine/Exploits/ClearSword/ClearSword.m",
    "Application/ESPOverlay/Sources/main.mm",
    "Application/ESPOverlay/Sources/LauncherViewController.mm",
    "Application/ESPOverlay/Sources/SDAuthClient.mm",
    "Application/ESPOverlay/ESP/DrawESP.mm",
    "Application/ESPOverlay/ESP/Kernel/DSSession.mm",
    "Application/ESPOverlay/ESP/DeltaForceOffsets.h",
    "Application/ESPOverlay/Info.plist",
    "Application/ESPOverlay/entitlements.plist",
    "Application/RuntimeDependencies/Frameworks/palera1n.framework/palera1n",
    "BaseBin/Makefile",
    "BaseBin/libjailbreak/Makefile",
    "BaseBin/libroothider/Makefile",
    "BaseBin/libroothider/src/sakura_policy.h",
    "BaseBin/ChOma/Makefile",
    "BaseBin/XPF/Makefile",
    "BaseBin/opainject/Makefile",
    "BaseBin/_external/include/libarchive/archive.h",
    "BaseBin/_external/modules/litehook/src/litehook.h",
    "Packages/Makefile",
    "Tools/prepare_dependencies.py",
    "Tools/build_memory_runtime.py",
    "Tools/sanitize_transport_app.py",
    "Tools/package_ipa.py",
]

DIR_REQUIRED = [
    "Application/ESPOverlay/ESP/ImGui",
    "Application/ESPOverlay/Exploitation/libjailbreak",
    "Application/ESPOverlay/Exploitation/Exploit/libkfd",
    "BaseBin/libjailbreak/src",
    "BaseBin/libroothider/src",
]

AFTER_DEPS_REQUIRED = [
    "BaseBin/basebin.tar",
    "BaseBin/basebin.tc",
    "BaseBin/.build/libjailbreak.dylib",
    "BaseBin/.build/libchoma.dylib",
    "BaseBin/.build/libxpf.dylib",
    "BaseBin/.include/libjailbreak/libjailbreak.h",
    "BaseBin/.include/choma/MachO.h",
    "BaseBin/.include/xpf/xpf.h",
    "Application/Dopamine/Resources/bootstrap_1800.tar.zst",
    "Application/Dopamine/Resources/bootstrap_1900.tar.zst",
    "Packages/libroot/libroot.deb",
    "Packages/basebin-link/basebin-link.deb",
    "Packages/libkrw-provider/libkrw-dopamine.deb",
]

APP_IDENTIFIER = "com.sakura.runtime.client"
APP_EXECUTABLE = "SakuraRuntime"


def check_plists() -> list[str]:
    problems: list[str] = []
    source = plistlib.loads((ROOT / "Application/ESPOverlay/Info.plist").read_bytes())
    # The transport staging step rewrites the built app's identity; the source
    # app keeps its own values, so only assert the executable name contract.
    if source.get("CFBundleExecutable") != "ESPOnlyPureTrollLive":
        problems.append(
            "Application/ESPOverlay/Info.plist: CFBundleExecutable="
            f"{source.get('CFBundleExecutable')!r}, expected ESPOnlyPureTrollLive"
        )
    pbx = (ROOT / "Application/Dopamine.xcodeproj/project.pbxproj").read_text(
        encoding="utf-8", errors="replace"
    )
    if f'"EXECUTABLE_NAME" = "{APP_EXECUTABLE}"' not in pbx:
        problems.append(
            "project.pbxproj: EXECUTABLE_NAME is not SakuraRuntime, packaged IPA "
            "identity checks will fail"
        )
    if APP_IDENTIFIER not in pbx:
        # prepare_dependencies rewrites the id, so absence here is only a warning
        print(f"note: {APP_IDENTIFIER} not found in pbxproj (staging rewrites it)")
    return problems


def main() -> int:
    problems: list[str] = []
    for rel in BASE_REQUIRED:
        if not (ROOT / rel).is_file():
            problems.append(f"missing file: {rel}")
    for rel in DIR_REQUIRED:
        if not (ROOT / rel).is_dir():
            problems.append(f"missing dir:  {rel}")
    if AFTER_DEPS:
        for rel in AFTER_DEPS_REQUIRED:
            if not (ROOT / rel).exists():
                problems.append(f"missing staged input: {rel}")
    problems.extend(check_plists())

    total = len(BASE_REQUIRED) + len(DIR_REQUIRED) + (len(AFTER_DEPS_REQUIRED) if AFTER_DEPS else 0)
    if problems:
        print(f"PREFLIGHT FAIL: {len(problems)} problem(s) of {total} checked")
        for p in problems:
            print("  -", p)
        return 1
    print(f"PREFLIGHT PASS: {total} inputs present" + (" (post-dependency staging)" if AFTER_DEPS else ""))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())