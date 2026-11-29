#!/usr/bin/env python3
"""Create the R20 transport app with neutral bundle paths and repaired Mach-O links."""

from __future__ import annotations

import argparse
import os
import plistlib
import shutil
import subprocess
from pathlib import Path


APP_EXECUTABLE = "SakuraRuntime"
APP_IDENTIFIER = "com.sakura.runtime.client"
APP_WRAPPER = "SakuraRuntime.app"

RESOURCE_RENAMES = {
    "bootstrap_1800.tar.zst": "runtime01.dat",
    "bootstrap_1900.tar.zst": "runtime02.dat",
    "basebin.tar": "runtime03.dat",
    "basebin.tc": "runtime04.dat",
    "Dopamine.roothide": "runtime05.dat",
    "libroot.deb": "package01.dat",
    "basebin-link.deb": "package02.dat",
    "libkrw-dopamine.deb": "package03.dat",
    "launchctl_1_1.2.0_iphoneos-arm64.deb": "package04.dat",
    "launchctl_1_1.2.0_iphoneos-arm64e.deb": "package05.dat",
}

LIBRARY_RENAMES = {
    "libjailbreak.dylib": "Core01.dylib",
    "libroothider.dylib": "Core02.dylib",
    "libchoma.dylib": "Core03.dylib",
    "libxpf.dylib": "Core04.dylib",
}

FRAMEWORK_RENAMES = {
    "Titan": "Engine01",
    "momentarius": "Engine02",
    "ClearSword": "Engine03",
    "DarkSword": "Engine04",
    "badRecovery": "Engine05",
    "dmaFail": "Engine06",
    "kfd": "Engine07",
    "multicast_bytecopy": "Engine08",
    "palera1n": "Engine09",
    "weightBufs": "Engine10",
}

LICENSE_RENAMES = {
    "LICENSE.md": "Notice01.md",
    "LICENSE_kfd.md": "Notice02.md",
    "LICENSE_weightBufs.md": "Notice03.md",
    "LICENSE_libgrabkernel2.md": "Notice04.md",
    "LICENSE_ElleKit.md": "Notice05.md",
    "LICENSE_Fugu15.md": "Notice06.md",
    "LICENSE_Fugu15_Rootful.md": "Notice07.md",
    "LICENSE_libc.md": "Notice08.md",
    "LICENSE_ChOma.md": "Notice09.md",
    "LICENSE_XPF.md": "Notice10.md",
    "LICENSE_opainject.md": "Notice11.md",
    "LICENSE_plooshinit.md": "Notice12.md",
    "LICENSE_dimentio.md": "Notice13.md",
    "LICENSE_Procursus.md": "Notice14.md",
    "LICENSE_Sileo.md": "Notice15.md",
    "LICENSE_Zebra.md": "Notice16.md",
}


def run(*args: str | os.PathLike[str], capture: bool = False) -> str:
    result = subprocess.run(
        [os.fspath(arg) for arg in args],
        check=True,
        text=True,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.PIPE if capture else None,
    )
    return result.stdout if capture else ""


def rename_required(root: Path, mapping: dict[str, str]) -> None:
    for old_name, new_name in mapping.items():
        source = root / old_name
        destination = root / new_name
        if not source.exists():
            raise FileNotFoundError(f"missing packaged input: {source}")
        if destination.exists():
            raise FileExistsError(f"destination already exists: {destination}")
        source.rename(destination)


def is_macho(path: Path) -> bool:
    if not path.is_file() or path.is_symlink():
        return False
    output = subprocess.run(
        ["/usr/bin/file", "-b", str(path)],
        check=True,
        stdout=subprocess.PIPE,
    ).stdout
    return b"Mach-O" in output


def macho_dependencies(path: Path) -> list[str]:
    lines = run("/usr/bin/otool", "-L", path, capture=True).splitlines()[1:]
    dependencies: list[str] = []
    for line in lines:
        value = line.strip().split(" (", 1)[0]
        if value:
            dependencies.append(value)
    return dependencies


def patch_load_commands(app: Path) -> tuple[list[Path], int]:
    macho_files = sorted(path for path in app.rglob("*") if is_macho(path))
    changes = 0
    load_mapping: dict[str, str] = {}
    for old_name, new_name in LIBRARY_RENAMES.items():
        load_mapping[f"@loader_path/{old_name}"] = f"@loader_path/{new_name}"
        load_mapping[f"@executable_path/{old_name}"] = f"@executable_path/{new_name}"
    for old_name, new_name in FRAMEWORK_RENAMES.items():
        load_mapping[f"@rpath/{old_name}.framework/{old_name}"] = (
            f"@rpath/{new_name}.framework/{new_name}"
        )

    for path in macho_files:
        dependencies = set(macho_dependencies(path))
        for old_value, new_value in load_mapping.items():
            if old_value in dependencies:
                run("/usr/bin/install_name_tool", "-change", old_value, new_value, path)
                changes += 1

        if path.name == "Core01.dylib" and path.parent.name == "Frameworks":
            nested_dependencies = set(macho_dependencies(path))
            for core_name in ("Core02.dylib", "Core03.dylib", "Core04.dylib"):
                loader_value = f"@loader_path/{core_name}"
                if loader_value in nested_dependencies:
                    run(
                        "/usr/bin/install_name_tool",
                        "-change",
                        loader_value,
                        f"@executable_path/{core_name}",
                        path,
                    )
                    changes += 1

    for new_name in LIBRARY_RENAMES.values():
        for path in app.rglob(new_name):
            if is_macho(path):
                run("/usr/bin/install_name_tool", "-id", f"@loader_path/{new_name}", path)
                changes += 1

    for new_name in FRAMEWORK_RENAMES.values():
        binary = app / "Frameworks" / f"{new_name}.framework" / new_name
        run(
            "/usr/bin/install_name_tool",
            "-id",
            f"@rpath/{new_name}.framework/{new_name}",
            binary,
        )
        changes += 1

    return macho_files, changes


def verify_links(app: Path, macho_files: list[Path]) -> int:
    checked = 0
    for path in macho_files:
        for dependency in macho_dependencies(path):
            candidate: Path | None = None
            if dependency.startswith("@executable_path/Core"):
                candidate = app / dependency.removeprefix("@executable_path/")
            elif dependency.startswith("@loader_path/Core"):
                candidate = path.parent / dependency.removeprefix("@loader_path/")
            elif dependency.startswith("@rpath/Engine"):
                candidate = app / "Frameworks" / dependency.removeprefix("@rpath/")
            if candidate is not None:
                checked += 1
                if not candidate.exists():
                    raise FileNotFoundError(
                        f"unresolved dependency for {path.relative_to(app)}: {dependency}"
                    )
    return checked


def sign_app(app: Path, ldid: Path, entitlements: Path, macho_files: list[Path]) -> None:
    for signature in sorted(app.rglob("_CodeSignature"), reverse=True):
        if signature.is_dir():
            shutil.rmtree(signature)

    main_binary = app / APP_EXECUTABLE
    for path in macho_files:
        if path != main_binary:
            run(ldid, "-S", path)
    run(ldid, f"-S{entitlements}", main_binary)
    run(ldid, "-s", app)

    for path in macho_files:
        if path != main_binary:
            run(
                "/usr/bin/codesign",
                "--force",
                "--sign",
                "-",
                "--generate-entitlement-der",
                path,
            )
    for framework in sorted((app / "Frameworks").glob("*.framework")):
        run(
            "/usr/bin/codesign",
            "--force",
            "--sign",
            "-",
            "--generate-entitlement-der",
            framework,
        )
    run(
        "/usr/bin/codesign",
        "--force",
        "--sign",
        "-",
        "--entitlements",
        entitlements,
        "--generate-entitlement-der",
        app,
    )

    for path in macho_files:
        run("/usr/bin/codesign", "--verify", "--strict", path)
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", app)


def update_frameworks(app: Path) -> None:
    frameworks = app / "Frameworks"
    for index, (old_name, new_name) in enumerate(FRAMEWORK_RENAMES.items(), start=1):
        old_wrapper = frameworks / f"{old_name}.framework"
        new_wrapper = frameworks / f"{new_name}.framework"
        if not old_wrapper.is_dir():
            raise FileNotFoundError(f"missing framework: {old_wrapper}")
        old_wrapper.rename(new_wrapper)

        old_binary = new_wrapper / old_name
        new_binary = new_wrapper / new_name
        if not old_binary.is_file():
            raise FileNotFoundError(f"missing framework binary: {old_binary}")
        old_binary.rename(new_binary)

        info_path = new_wrapper / "Info.plist"
        info = plistlib.loads(info_path.read_bytes())
        info["CFBundleExecutable"] = new_name
        info["CFBundleName"] = new_name
        info["CFBundleIdentifier"] = f"com.sakura.runtime.engine{index:02d}"
        info_path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))

    engine09 = frameworks / "Engine09.framework"
    helper = engine09 / "exploit_server"
    if helper.exists():
        helper.rename(engine09 / "helper01")

    for nested in frameworks.rglob("libjailbreak.dylib"):
        nested.rename(nested.with_name("Core01.dylib"))


def prepare(source: Path, destination: Path, ldid: Path, entitlements: Path) -> None:
    if destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(source, destination, symlinks=True)
    run("/usr/bin/xattr", "-rc", destination)

    info_path = destination / "Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    source_executable = info.get("CFBundleExecutable")
    if source_executable != APP_EXECUTABLE:
        raise ValueError(f"unexpected source executable: {source_executable!r}")
    info["CFBundleIdentifier"] = APP_IDENTIFIER
    info["CFBundleExecutable"] = APP_EXECUTABLE
    info["CFBundleShortVersionString"] = "3.3.16"
    info["CFBundleVersion"] = "346"
    info["SakuraBuild"] = "sakura-hanabi-roothide-r20-transport"
    info_path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))

    rename_required(destination, RESOURCE_RENAMES)
    rename_required(destination, LIBRARY_RENAMES)
    rename_required(destination, LICENSE_RENAMES)
    update_frameworks(destination)

    macho_files, load_changes = patch_load_commands(destination)
    checked_links = verify_links(destination, macho_files)
    sign_app(destination, ldid, entitlements, macho_files)

    entitlements_bytes = subprocess.check_output(
        [str(ldid), "-e", str(destination / APP_EXECUTABLE)]
    )
    embedded = plistlib.loads(entitlements_bytes)
    if embedded.get("application-identifier") != APP_IDENTIFIER:
        raise ValueError("signed application identifier does not match R20 identity")
    if embedded.get("platform-application") is not True:
        raise ValueError("platform-application entitlement was not preserved")

    print(f"TRANSPORT APP PASS: {destination}")
    print(f"MACHO_FILES={len(macho_files)}")
    print(f"LOAD_COMMAND_CHANGES={load_changes}")
    print(f"RESOLVED_APP_LINKS={checked_links}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("source_app", type=Path)
    parser.add_argument("destination_app", type=Path)
    parser.add_argument("--ldid", required=True, type=Path)
    parser.add_argument("--entitlements", required=True, type=Path)
    args = parser.parse_args()
    for required in (args.source_app, args.ldid, args.entitlements):
        if not required.exists():
            raise SystemExit(f"missing input: {required}")
    prepare(
        args.source_app.resolve(),
        args.destination_app.resolve(),
        args.ldid.resolve(),
        args.entitlements.resolve(),
    )


if __name__ == "__main__":
    main()
