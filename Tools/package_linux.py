#!/usr/bin/env python3
"""Assemble EDGRuntime.app, apply the R20 transport identity, sign and zip.

This is the Linux replacement for `Tools/sanitize_transport_app.py` +
`Tools/package_ipa.py`: the same renames and the same signing order, but the
Mach-O dependency rewriting is done with `Tools/macho_edit.py` (pure python)
instead of `install_name_tool`/`otool`, `ldid` replaces `codesign`, and the
archive is written by `zipfile` instead of `/usr/bin/zip`.

    python3 Tools/package_linux.py --ldid /opt/ldid --out dist/EDG-R20.ipa
"""
from __future__ import annotations

import argparse
import hashlib
import os
import plistlib
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
APP = REPO / 'Application'
WORK = REPO / 'Build' / 'linux'
ASSETS = REPO / 'Tools' / 'linux_assets'

sys.path.insert(0, str(REPO / 'Tools'))
import macho_edit  # noqa: E402

APP_EXECUTABLE = 'EDGRuntime'
APP_IDENTIFIER = 'com.edg.dfm'
APP_WRAPPER = 'EDGRuntime.app'
BUNDLE_NAME = 'EDG'
VERSION = '3.3.16'
BUILD = '346'

RESOURCE_RENAMES = {
    'bootstrap_1800.tar.zst': 'runtime01.dat',
    'bootstrap_1900.tar.zst': 'runtime02.dat',
    'basebin.tar': 'runtime03.dat',
    'basebin.tc': 'runtime04.dat',
    'Dopamine.roothide': 'runtime05.dat',
    'libroot.deb': 'package01.dat',
    'basebin-link.deb': 'package02.dat',
    'libkrw-dopamine.deb': 'package03.dat',
    'launchctl_1_1.2.0_iphoneos-arm64.deb': 'package04.dat',
    'launchctl_1_1.2.0_iphoneos-arm64e.deb': 'package05.dat',
}

LIBRARY_RENAMES = {
    'libjailbreak.dylib': 'Core01.dylib',
    'libroothider.dylib': 'Core02.dylib',
    'libchoma.dylib': 'Core03.dylib',
    'libxpf.dylib': 'Core04.dylib',
}

FRAMEWORK_RENAMES = {
    'Titan': 'Engine01',
    'momentarius': 'Engine02',
    'ClearSword': 'Engine03',
    'DarkSword': 'Engine04',
    'badRecovery': 'Engine05',
    'dmaFail': 'Engine06',
    'kfd': 'Engine07',
    'multicast_bytecopy': 'Engine08',
    'palera1n': 'Engine09',
    'weightBufs': 'Engine10',
}

LICENSE_RENAMES = {
    'LICENSE.md': 'Notice01.md',
    'LICENSE_kfd.md': 'Notice02.md',
    'LICENSE_weightBufs.md': 'Notice03.md',
    'LICENSE_libgrabkernel2.md': 'Notice04.md',
    'LICENSE_ElleKit.md': 'Notice05.md',
    'LICENSE_Fugu15.md': 'Notice06.md',
    'LICENSE_Fugu15_Rootful.md': 'Notice07.md',
    'LICENSE_libc.md': 'Notice08.md',
    'LICENSE_ChOma.md': 'Notice09.md',
    'LICENSE_XPF.md': 'Notice10.md',
    'LICENSE_opainject.md': 'Notice11.md',
    'LICENSE_plooshinit.md': 'Notice12.md',
    'LICENSE_dimentio.md': 'Notice13.md',
    'LICENSE_Procursus.md': 'Notice14.md',
    'LICENSE_Sileo.md': 'Notice15.md',
    'LICENSE_Zebra.md': 'Notice16.md',
}

BLOCKED_NAME = re.compile(
    r'dopamine|esponlypuretrolllive|sakura|libjailbreak|libroot|libkrw|roothide|'
    r'(?:^|/)kfd(?:\.|/)|palera1n|bootstrap_|basebin|hikari|exploit_server',
    re.IGNORECASE,
)

FINAL_INFO = {
    'CFBundleExecutable': APP_EXECUTABLE,
    'CFBundleIdentifier': APP_IDENTIFIER,
    'CFBundleName': BUNDLE_NAME,
    'CFBundleDisplayName': BUNDLE_NAME,
    'CFBundleShortVersionString': VERSION,
    'CFBundleVersion': BUILD,
    'CFBundlePackageType': 'APPL',
    'CFBundleInfoDictionaryVersion': '6.0',
    'CFBundleDevelopmentRegion': 'en',
    'CFBundleSupportedPlatforms': ['iPhoneOS'],
    'LSRequiresIPhoneOS': True,
    'MinimumOSVersion': '15.0',
    'UIDeviceFamily': [1, 2],
    'UILaunchStoryboardName': 'LaunchScreen',
    'UIRequiredDeviceCapabilities': ['arm64'],
    'UISupportedInterfaceOrientations~iphone': [
        'UIInterfaceOrientationPortrait',
        'UIInterfaceOrientationLandscapeLeft',
        'UIInterfaceOrientationLandscapeRight',
    ],
    'UISupportedInterfaceOrientations~ipad': [
        'UIInterfaceOrientationPortrait',
        'UIInterfaceOrientationPortraitUpsideDown',
        'UIInterfaceOrientationLandscapeLeft',
        'UIInterfaceOrientationLandscapeRight',
    ],
    'UIApplicationSupportsIndirectInputEvents': True,
    'DTPlatformName': 'iphoneos',
    'DTSDKName': 'iphoneos16.5',
    'DTPlatformVersion': '16.5',
    'DTCompiler': 'com.apple.compilers.llvm.clang.1_0',
    # Linux runner has no actool, so Assets.car (prebuilt in Tools/linux_assets)
    # cannot be regenerated from Assets.xcassets. Point the launcher icon at
    # plain PNGs shipped at the bundle root via CFBundleIconFiles instead of the
    # stale CFBundleIconName inside Assets.car.
    'CFBundleIcons': {'CFBundlePrimaryIcon': {'CFBundleIconFiles': ['AppIcon60x60']}},
    'CFBundleIcons~ipad': {'CFBundlePrimaryIcon': {'CFBundleIconFiles': ['AppIcon76x76']}},
}


class PackageError(SystemExit):
    pass


def run(argv: list[str], capture: bool = True) -> str:
    result = subprocess.run([str(a) for a in argv], stdout=subprocess.PIPE if capture else None,
                            stderr=subprocess.STDOUT if capture else None, text=True, errors='replace')
    if result.returncode != 0:
        raise PackageError(f'command failed ({result.returncode}): {" ".join(str(a) for a in argv)}\n'
                           f'{(result.stdout or "")[-4000:]}')
    return result.stdout or ''


def copy(src: Path, dst: Path, required: bool = True):
    if not src.exists():
        if required:
            raise PackageError(f'missing build input: {src}')
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.is_dir():
        if dst.exists():
            shutil.rmtree(dst)
        shutil.copytree(src, dst, symlinks=True)
    else:
        shutil.copy2(src, dst)


def find_one(root: Path, pattern: str) -> Path | None:
    matches = sorted(root.rglob(pattern))
    return matches[0] if matches else None


# --------------------------------------------------------------------- bundle
def assemble(source_app: Path | None, app: Path, plan: dict):
    if source_app:
        copy(source_app, app)
        return
    if app.exists():
        shutil.rmtree(app)
    app.mkdir(parents=True)

    binary = WORK / 'app' / APP_EXECUTABLE
    if not binary.is_file():
        raise PackageError(f'compiled executable missing: {binary}')
    copy(binary, app / APP_EXECUTABLE)
    (app / APP_EXECUTABLE).chmod(0o755)

    info = plistlib.loads((APP / 'Dopamine/Info.plist').read_bytes())
    info.update(FINAL_INFO)
    info['EDGBuild'] = 'edg-roothide-r20-linux-cross'
    (app / 'Info.plist').write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))

    # compiled asset catalog + storyboard (actool/ibtool are not available here)
    copy(ASSETS / 'Assets.car', app / 'Assets.car')
    copy(ASSETS / 'Base.lproj/LaunchScreen.storyboardc',
         app / 'Base.lproj/LaunchScreen.storyboardc')

    # Home-screen icon: Assets.car ships a *stale* AppIcon (actool cannot run on
    # Linux), so the icon that was edited in Assets.xcassets never reaches the
    # IPA. Ship the current PNGs at the bundle root and reference them through
    # CFBundleIconFiles (set in FINAL_INFO).  Sizes: 60pt@2x=120, 60pt@3x=180,
    # iPad 76pt@2x=152.
    icon_set = APP / 'Dopamine/Assets.xcassets/AppIcon.appiconset'
    icon_map = {
        'AppIcon60x60@2x.png': 'Icon-Small-40@3x.png',
        'AppIcon60x60@3x.png': 'Icon-60@3x.png',
        'AppIcon76x76@2x.png': 'Icon-76@2x.png',
    }
    for dst_name, src_name in icon_map.items():
        src_icon = icon_set / src_name
        if src_icon.is_file():
            copy(src_icon, app / dst_name, required=False)
        else:
            print(f'   warn: icon source missing {src_icon}', flush=True)

    # localisations (the storyboard compiles to .storyboardc, which we ship instead)
    for lproj in sorted(APP.glob('Dopamine/*.lproj')):
        for item in sorted(lproj.iterdir()):
            if item.suffix == '.storyboard' or item.suffix == '.xib':
                continue
            copy(item, app / lproj.name / item.name)

    # plists and loose resources
    for rel in ('Dopamine/UI/Settings/Credits.plist', 'Dopamine/UI/Themes/Themes.plist'):
        copy(APP / rel, app / Path(rel).name)
    if (APP / 'ESPOverlay/Resources').is_dir():
        for item in sorted((APP / 'ESPOverlay/Resources').iterdir()):
            copy(item, app / item.name)

    # jailbreak payloads (debs, bootstraps, licences)
    for pattern in ('Dopamine/Resources/*.deb', 'Dopamine/Resources/bootstrap_*.tar.zst',
                    'Dopamine/Resources/*.md'):
        for path in sorted(APP.glob(pattern)):
            copy(path, app / path.name, required=False)
    for pattern in ('Packages/libroot/libroot.deb', 'Packages/basebin-link/basebin-link.deb',
                    'Packages/libkrw-provider/libkrw-dopamine.deb',
                    'Packages/additional/launchctl_*.deb'):
        for path in sorted(REPO.glob(pattern)):
            copy(path, app / path.name, required=False)
    for rel in ('BaseBin/basebin.tar', 'BaseBin/basebin.tc'):
        copy(REPO / rel, app / Path(rel).name)
    copy(APP / 'Dopamine/Resources/Dopamine.roothide', app / 'Dopamine.roothide')

    # frameworks and injected dylibs
    for name in FRAMEWORK_RENAMES:
        if name == 'palera1n':
            copy(APP / 'RuntimeDependencies/Frameworks/palera1n.framework',
                 app / 'Frameworks/palera1n.framework')
            continue
        wrapper = WORK / 'frameworks' / f'{name}.framework'
        if not wrapper.is_dir():
            raise PackageError(f'framework was not built: {wrapper}')
        copy(wrapper, app / 'Frameworks' / f'{name}.framework')
    for lib in ('libjailbreak.dylib', 'libchoma.dylib', 'libxpf.dylib', 'libroothider.dylib'):
        candidates = [REPO / 'BaseBin/.build' / lib, WORK / 'lib' / lib]
        source = next((p for p in candidates if p.is_file()), None)
        if not source:
            raise PackageError(f'missing runtime dylib: {lib}')
        copy(source, app / lib)


# --------------------------------------------------------------------- mach-o
def macho_files(app: Path) -> list[Path]:
    return sorted(p for p in app.rglob('*') if macho_edit.is_macho(p))


def load_mapping() -> dict[str, str]:
    mapping: dict[str, str] = {}
    for old, new in LIBRARY_RENAMES.items():
        # Every Core0X dylib sits at the top of the app bundle, so both
        # @loader_path (could resolve inside <Name>.framework for a framework
        # binary) and @executable_path are rewritten to @executable_path.
        mapping[f'@loader_path/{old}'] = f'@executable_path/{new}'
        mapping[f'@executable_path/{old}'] = f'@executable_path/{new}'
    for old, new in FRAMEWORK_RENAMES.items():
        mapping[f'@rpath/{old}.framework/{old}'] = f'@rpath/{new}.framework/{new}'
    # palera1n.framework ships an *absolute* LC_ID_DYLIB (/usr/lib/palera1n.dylib).
    # The linker copies it verbatim into EDGRuntime's LC_LOAD_DYLIB, so dyld on
    # iOS aborts at launch with "Library not loaded: /usr/lib/palera1n.dylib".
    # The generic @rpath mapping above never matches it - rewrite it explicitly.
    mapping['/usr/lib/palera1n.dylib'] = '@rpath/Engine09.framework/Engine09'
    return mapping


def patch_load_commands(app: Path) -> tuple[list[Path], int]:
    files = macho_files(app)
    mapping = load_mapping()
    changes = 0
    for path in files:
        present = {value for _, value in macho_edit.dylib_paths(path)}
        for old, new in mapping.items():
            if old in present and old != new:
                changes += macho_edit.change(path, old, new)
        if path.name == 'Core01.dylib' and path.parent.name == 'Frameworks':
            nested = {value for _, value in macho_edit.dylib_paths(path)}
            for core in ('Core02.dylib', 'Core03.dylib', 'Core04.dylib'):
                loader = f'@loader_path/{core}'
                if loader in nested:
                    changes += macho_edit.change(path, loader, f'@executable_path/{core}')

    for new in LIBRARY_RENAMES.values():
        for path in app.rglob(new):
            if macho_edit.is_macho(path):
                changes += macho_edit.set_id(path, f'@loader_path/{new}')
    for new in FRAMEWORK_RENAMES.values():
        binary = app / 'Frameworks' / f'{new}.framework' / new
        if macho_edit.is_macho(binary):
            changes += macho_edit.set_id(binary, f'@rpath/{new}.framework/{new}')
    return files, changes


def verify_links(app: Path, files: list[Path]) -> int:
    checked = 0
    for path in files:
        for _, dependency in macho_edit.dylib_paths(path):
            candidate = None
            if dependency.startswith('@executable_path/Core'):
                candidate = app / dependency.removeprefix('@executable_path/')
            elif dependency.startswith('@loader_path/Core'):
                candidate = path.parent / dependency.removeprefix('@loader_path/')
            elif dependency.startswith('@rpath/Engine'):
                relative = dependency.removeprefix('@rpath/')
                framework, _, binary = relative.partition('.framework/')
                candidate = app / 'Frameworks' / f'{framework}.framework' / binary
            if candidate is not None:
                checked += 1
                if not candidate.exists():
                    raise PackageError(f'unresolved dependency for {path.relative_to(app)}: {dependency}')
    return checked


# --------------------------------------------------------------------- signing
def sign(app: Path, ldid: Path, entitlements: Path, files: list[Path]):
    for signature in sorted(app.rglob('_CodeSignature'), reverse=True):
        if signature.is_dir():
            shutil.rmtree(signature)
    main_binary = app / APP_EXECUTABLE
    for path in files:
        if path != main_binary:
            run([ldid, '-S', path])
    run([ldid, f'-S{entitlements}', main_binary])
    run([ldid, '-s', app])

    embedded = plistlib.loads(subprocess.check_output([str(ldid), '-e', str(main_binary)]))
    if embedded.get('application-identifier') != APP_IDENTIFIER:
        raise PackageError(f"application-identifier mismatch: {embedded.get('application-identifier')!r}")
    if embedded.get('platform-application') is not True:
        raise PackageError('platform-application entitlement was not preserved')
    return embedded


# --------------------------------------------------------------------- zip
def zip_dir(source: Path, destination: Path):
    destination.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(destination, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for root, dirs, files in os.walk(source):
            dirs.sort()
            for name in sorted(dirs):
                path = Path(root) / name
                archive.write(path, path.relative_to(source).as_posix() + '/')
            for name in sorted(files):
                path = Path(root) / name
                if name == '.DS_Store':
                    continue
                archive.write(path, path.relative_to(source).as_posix())


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument('--ldid', required=True, type=Path)
    parser.add_argument('--out', default='dist/EDG-R20.ipa', type=Path)
    parser.add_argument('--work', default=WORK, type=Path)
    parser.add_argument('--stage-app', default=None, type=Path,
                        help='reuse an already assembled app bundle instead of rebuilding it')
    parser.add_argument('--skip-transport', action='store_true',
                        help='only assemble/sign the plain app (debugging)')
    args = parser.parse_args(argv)

    if not args.ldid.is_file():
        raise PackageError(f'ldid not found: {args.ldid}')
    entitlements = REPO / 'Application/Dopamine/Dopamine.entitlements'

    work = args.work
    app = work / APP_WRAPPER
    plan: dict = {}
    assemble(args.stage_app, app, plan)

    files, changes = patch_load_commands(app)
    print(f'Mach-O files     : {len(files)}')
    print(f'load-command edits: {changes}')

    if not args.skip_transport:
        for old, new in RESOURCE_RENAMES.items():
            source = app / old
            if not source.exists():
                raise PackageError(f'missing packaged input: {source}')
            if (app / new).exists():
                raise PackageError(f'destination already exists: {app / new}')
            source.rename(app / new)
        for old, new in LIBRARY_RENAMES.items():
            source = app / old
            if not source.exists():
                raise PackageError(f'missing packaged input: {source}')
            source.rename(app / new)
        for old, new in LICENSE_RENAMES.items():
            source = app / old
            if not source.exists():
                raise PackageError(f'missing packaged input: {source}')
            source.rename(app / new)

        frameworks = app / 'Frameworks'
        for index, (old, new) in enumerate(FRAMEWORK_RENAMES.items(), start=1):
            wrapper = frameworks / f'{old}.framework'
            if not wrapper.is_dir():
                raise PackageError(f'missing framework: {wrapper}')
            wrapper.rename(frameworks / f'{new}.framework')
            wrapper = frameworks / f'{new}.framework'
            binary = wrapper / old
            if not binary.is_file():
                raise PackageError(f'missing framework binary: {binary}')
            binary.rename(wrapper / new)
            info_path = wrapper / 'Info.plist'
            info = plistlib.loads(info_path.read_bytes()) if info_path.is_file() else {}
            info['CFBundleExecutable'] = new
            info['CFBundleName'] = new
            info['CFBundleIdentifier'] = f'com.sakura.runtime.engine{index:02d}'
            info_path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))

        engine09 = frameworks / 'Engine09.framework'
        helper = engine09 / 'exploit_server'
        if helper.exists():
            helper.rename(engine09 / 'helper01')
        for nested in frameworks.rglob('libjailbreak.dylib'):
            nested.rename(nested.with_name('Core01.dylib'))

        # the renames moved the binaries, so re-run the id/link pass once more
        files, extra = patch_load_commands(app)
        print(f'post-rename edits : {extra}')

    checked = verify_links(app, files)
    embedded = sign(app, args.ldid, entitlements, files)
    (REPO / 'embedded-entitlements.plist').write_bytes(
        plistlib.dumps(embedded, fmt=plistlib.FMT_XML))

    info = plistlib.loads((app / 'Info.plist').read_bytes())
    assert info['CFBundleExecutable'] == APP_EXECUTABLE, info['CFBundleExecutable']
    assert info['CFBundleIdentifier'] == APP_IDENTIFIER
    assert info['CFBundleDisplayName'] == BUNDLE_NAME and info['CFBundleName'] == BUNDLE_NAME
    assert info['CFBundleShortVersionString'] == VERSION and info['CFBundleVersion'] == BUILD

    staging = work / 'payload'
    if staging.exists():
        shutil.rmtree(staging)
    payload = staging / 'Payload'
    payload.mkdir(parents=True)
    shutil.copytree(app, payload / APP_WRAPPER, symlinks=True)

    output = (REPO / args.out).resolve() if not args.out.is_absolute() else args.out
    temporary = output.with_suffix('.ipa.part')
    zip_dir(staging, temporary)
    with zipfile.ZipFile(temporary) as archive:
        assert archive.testzip() is None, 'zip CRC check failed'
        names = archive.namelist()
        blocked = [name for name in names if BLOCKED_NAME.search(name)]
        if blocked:
            raise PackageError('blocked transport names remain: ' + ', '.join(blocked[:20]))
        packed = plistlib.loads(archive.read(f'Payload/{APP_WRAPPER}/Info.plist'))
        assert packed['CFBundleIdentifier'] == APP_IDENTIFIER
        assert archive.getinfo(f'Payload/{APP_WRAPPER}/{APP_EXECUTABLE}').file_size > 1_000_000
    temporary.replace(output)

    digest = run([sys.executable, str(REPO / 'Tools/macho_auth_hash.py'),
                  str(app / APP_EXECUTABLE)]).strip()
    sha256 = hashlib.sha256(output.read_bytes()).hexdigest()
    print(f'transport links   : {checked} resolved')
    print(f'application-id    : {embedded["application-identifier"]}')
    print(f'macho_auth_hash   : {digest}')
    print(f'ipa sha256        : {sha256}')
    print(f'ipa bytes         : {output.stat().st_size}')
    print(f'IPA PASS: {output}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))