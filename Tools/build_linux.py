#!/usr/bin/env python3
"""Cross-compile the R20 app (EDGRuntime) and its exploit frameworks on Linux.

Xcode is not involved: an iPhoneOS SDK is downloaded separately, clang compiles
every translation unit listed in `Application/Dopamine.xcodeproj/project.pbxproj`
and `ld64.lld` links the Mach-O images.  The resulting bundle is packed by
`Tools/package_linux.py`.

    python3 Tools/build_linux.py --sdk /opt/iPhoneOS16.5.sdk --jobs 4

Stages (`--stage`): deps, roothider, frameworks, app, all
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
APP = REPO / 'Application'
WORK = REPO / 'Build' / 'linux'

sys.path.insert(0, str(REPO / 'Tools'))
import xcodeproj_sources as xproj  # noqa: E402

PROJECT = APP / 'Dopamine.xcodeproj' / 'project.pbxproj'

IOS_MIN = '15.0'
APP_EXECUTABLE = 'EDGRuntime'

FRAMEWORK_TARGETS = ['Titan', 'momentarius', 'ClearSword', 'DarkSword', 'badRecovery',
                     'dmaFail', 'kfd', 'multicast_bytecopy', 'weightBufs']

# framework target -> (source dir, extra frameworks, extra libraries)
FRAMEWORK_RECIPES = {
    'Titan': ('Dopamine/Exploits/Titan', ['IOKit', 'IOSurface'], []),
    'momentarius': ('Dopamine/Exploits/momentarius', ['IOKit', 'IOSurface'], []),
    'ClearSword': ('Dopamine/Exploits/ClearSword', ['IOKit', 'IOSurface'], []),
    'DarkSword': ('Dopamine/Exploits/DarkSword', ['IOKit', 'IOSurface'], []),
    'badRecovery': ('Dopamine/Exploits/badRecovery', ['IOKit'], []),
    'dmaFail': ('Dopamine/Exploits/dmaFail', ['IOKit'], []),
    'kfd': ('Dopamine/Exploits/kfd', ['IOKit', 'IOSurface'], []),
    'multicast_bytecopy': ('Dopamine/Exploits/multicast_bytecopy', ['IOKit', 'IOSurface'], []),
    'weightBufs': ('Dopamine/Exploits/weightBufs', ['IOKit', 'IOSurface', 'CoreML'], []),
}

# Synchronised folders (Xcode 16 "PBXFileSystemSynchronizedRootGroup") are not
# expanded into a sources phase, so the files have to come from disk.
SYNCED_SOURCE_DIRS = {
    'ClearSword': 'Dopamine/Exploits/ClearSword',
}

SOURCE_SUFFIXES = {'.m': 'objc', '.mm': 'objc++', '.c': 'c', '.cc': 'c++', '.cpp': 'c++', '.s': 'asm', '.S': 'asm'}

APP_FRAMEWORKS = [
    'Foundation', 'UIKit', 'CoreGraphics', 'CoreText', 'QuartzCore', 'CoreImage',
    'ImageIO', 'Metal', 'MetalKit', 'AVFoundation', 'Security', 'CoreServices',
    'CoreFoundation', 'Photos', 'LocalAuthentication', 'IOSurface', 'IOKit',
    'CoreML', 'CoreMedia', 'CoreVideo', 'AudioToolbox', 'UniformTypeIdentifiers',
]

APP_LIBRARIES = ['z', 'c++', 'objc', 'compression', 'proc', 'MobileGestalt']

APP_STUB_FRAMEWORKS = [
    'Application/Frameworks/Preferences.framework/Preferences.tbd',
    'Application/ESPOverlay/libraries/BackBoardServices.tbd',
    'Application/ESPOverlay/libraries/FrontBoardServices.tbd',
    'Application/ESPOverlay/libraries/GraphicsServices.tbd',
    'Application/ESPOverlay/libraries/SpringBoardServices.tbd',
]

APP_STATIC_LIBS = [
    'Application/Dopamine/Dependencies/libgrabkernel2.a',
    'Application/Dopamine/Dependencies/libpartial.a',
    'BaseBin/dopamine/external/lib/libzstd.a',
]

APP_DYLIBS = ['jailbreak', 'choma', 'xpf', 'roothider']


class Builder:
    def __init__(self, sdk: Path, jobs: int, cc: str, ld: str, verbose: bool = False):
        self.sdk = sdk
        self.jobs = max(1, jobs)
        self.cc = cc
        self.ld = ld
        self.verbose = verbose
        self.failures: list[tuple[str, str]] = []
        self.warnings = 0
        self.compiled = 0
        self.linked: list[str] = []

    # ---------------------------------------------------------------- helpers
    def run(self, argv: list[str], *, capture: bool = True, cwd: Path | None = None):
        if self.verbose:
            print('$', ' '.join(argv), flush=True)
        return subprocess.run([str(a) for a in argv], cwd=cwd or REPO,
                              stdout=subprocess.PIPE if capture else None,
                              stderr=subprocess.STDOUT if capture else None,
                              text=True, errors='replace')

    def include_flags(self) -> list[str]:
        paths = [
            'BaseBin/.include',
            'BaseBin/.include/libjailbreak', 'BaseBin/.include/choma', 'BaseBin/.include/xpf',
            'BaseBin/.include/libroothider', 'BaseBin/_external/include',
            'BaseBin/_external/frameworks',
            'BaseBin/libjailbreak/src', 'BaseBin/ChOma/src', 'BaseBin/XPF/src',
            'Application', 'Application/Dopamine', 'Application/Dopamine/Headers',
            'Application/Dopamine/UI', 'Application/Dopamine/Jailbreak',
            'Application/ESPOverlay', 'Application/ESPOverlay/Sources',
            'Application/ESPOverlay/Protection', 'Application/ESPOverlay/ESP',
            'Application/ESPOverlay/ESP/Headers', 'Application/ESPOverlay/ESP/HUD',
            'Application/ESPOverlay/ESP/Auth',
            'Application/ESPOverlay/ESP/ImGui', 'Application/ESPOverlay/ESP/Kernel',
            'Application/ESPOverlay/ESP/HanaBi', 'Application/ESPOverlay/Exploitation',
            'Application/ESPOverlay/Exploitation/libjailbreak',
            'Application/ESPOverlay/External/include',
        ]
        flags: list[str] = []
        for rel in paths:
            candidate = REPO / rel
            if candidate.is_dir():
                flags += ['-I', str(candidate)]
        return flags

    def base_flags(self, language: str) -> list[str]:
        flags = [
            # arm64e is mandatory: libjailbreak writes kernel pointers through
            # kptr_sign/pacia.  Built as plain arm64 the PAC instructions are
            # simply not emitted, so the signed pointer degrades to an
            # unauthenticated one and the kernel faults on it (pc=0).
            '-target', f'arm64e-apple-ios{IOS_MIN}',
            '-arch', 'arm64e',
            '-isysroot', str(self.sdk),
            '-miphoneos-version-min=' + IOS_MIN,
            '-Os', '-g0', '-DNDEBUG=1',
            '-fmessage-length=0', '-Wno-everything',
            '-fblocks',
        ]
        if language in ('objc', 'objc++'):
            flags += ['-fobjc-arc', '-fobjc-exceptions']
        if language == 'objc++':
            flags += ['-std=gnu++20', '-fobjc-arc']
        elif language == 'c++':
            flags += ['-std=gnu++20']
        elif language == 'c':
            flags += ['-std=gnu11']
        flags += self.include_flags()
        return flags

    def link_flags(self) -> list[str]:
        flags: list[str] = []
        if self.ld:
            if '/' in self.ld or '\\' in self.ld:
                flags.append('--ld-path=' + self.ld)
            else:
                flags.append('-fuse-ld=' + self.ld)
        # ld64.lld 不像 Apple 的 ld64 那样能从 -target 推断平台，缺这两条会报：
        #   ld64.lld: error: must specify -platform_version
        #   ld64.lld: error: missing or unsupported -arch arm64e
        flags.append('-Wl,-platform_version,ios,' + IOS_MIN + ',' + IOS_MIN)
        flags.append('-Wl,-arch,arm64e')
        return flags

    def sdk_lib(self, name: str) -> list[str]:
        """Resolve `-l<name>` against the SDK when the tbd name is versioned."""
        for candidate in (f'lib{name}.tbd', f'lib{name}.0.tbd'):
            path = self.sdk / 'usr' / 'lib' / candidate
            if path.is_file():
                return [str(path)]
        return ['-l' + name]

    # ---------------------------------------------------------------- stages
    def stage_deps(self):
        print('== stage deps: prepare_dependencies.py', flush=True)
        # BaseBin/libjailbreak is compiled by this builder, so the macOS-only
        # `make -C BaseBin/libjailbreak` (needs xcrun) must be skipped.
        os.environ['R20_SKIP_MEMORY_RUNTIME'] = '1'
        result = self.run([sys.executable, 'Tools/prepare_dependencies.py'], capture=False)
        if result.returncode != 0:
            raise SystemExit('prepare_dependencies.py failed')

    def sources_for(self, target: str, plan: dict) -> list[str]:
        paths = [p for p in plan.get(target, []) if Path(p).suffix in SOURCE_SUFFIXES]
        synced = SYNCED_SOURCE_DIRS.get(target)
        if synced:
            for path in sorted((REPO / synced).rglob('*')):
                if path.is_file() and path.suffix in SOURCE_SUFFIXES:
                    relpath = path.relative_to(APP).as_posix()
                    if relpath not in paths:
                        paths.append(relpath)
        return paths

    def compile_one(self, rel_source: str, out: Path, extra: list[str] | None = None) -> bool:
        source = REPO / 'Application' / rel_source
        suffix = source.suffix
        language = SOURCE_SUFFIXES.get(suffix, 'c')
        if not source.is_file():
            self.failures.append((rel_source, 'source file missing'))
            return False
        out.parent.mkdir(parents=True, exist_ok=True)
        argv = [self.cc] + self.base_flags(language) + (extra or []) + ['-c', str(source), '-o', str(out)]
        result = self.run(argv)
        if result.returncode != 0:
            self.failures.append((rel_source, result.stdout or 'compiler failed'))
            return False
        if result.stdout and ' warning: ' in result.stdout:
            self.warnings += 1
        self.compiled += 1
        return True

    def compile_many(self, jobs_list: list[tuple[str, Path, list[str] | None]]) -> int:
        before = len(self.failures)

        def work(item):
            rel, out, extra = item
            if out.exists() and out.stat().st_mtime >= (REPO / 'Application' / rel).stat().st_mtime:
                self.compiled += 1
                return True
            return self.compile_one(rel, out, extra)

        with ThreadPoolExecutor(max_workers=self.jobs) as pool:
            list(pool.map(work, jobs_list))
        return len(self.failures) - before

    def build_libroothider(self):
        print('== stage roothider: BaseBin/libroothider', flush=True)
        src_dir = REPO / 'BaseBin/libroothider/src'
        sources = sorted(p for p in src_dir.rglob('*') if p.suffix in SOURCE_SUFFIXES)
        objects: list[Path] = []
        failed = 0
        for path in sources:
            out = WORK / 'obj' / 'roothider' / (path.relative_to(REPO).as_posix().replace('/', '_') + '.o')
            out.parent.mkdir(parents=True, exist_ok=True)
            objects.append(out)
            language = SOURCE_SUFFIXES.get(path.suffix, 'c')
            argv = [self.cc] + self.base_flags(language) + [
                '-I', str(REPO / 'BaseBin/.include'),
                '-I', str(REPO / 'BaseBin/_external/include'),
                '-I', str(REPO / 'BaseBin/libroothider/src'),
                '-c', str(path), '-o', str(out)]
            result = self.run(argv)
            if result.returncode != 0:
                failed += 1
                self.failures.append((path.relative_to(REPO).as_posix(), result.stdout or ''))
        if failed:
            print(f'   roothider compile failures: {failed}/{len(sources)}', flush=True)
            return False
        self.compiled += len(sources)

        output = WORK / 'lib' / 'libroothider.dylib'
        output.parent.mkdir(parents=True, exist_ok=True)
        argv = [self.cc] + self.base_flags('objc') + self.link_flags() + [
            '-dynamiclib',
            '-Wl,-install_name,@loader_path/libroothider.dylib',
            '-Wl,-headerpad,0x800',
            '-Wl,-rpath,@loader_path/present', '-Wl,-rpath,@loader_path/fallback',
            '-o', str(output)] + [str(o) for o in objects] + [
            '-L', str(REPO / 'BaseBin/.build'),
            '-ljailbreak', '-lchoma', '-lxpf',
            '-lc++',
        ]
        ellekit = REPO / 'BaseBin/_external/lib/libellekit.tbd'
        if ellekit.is_file():
            argv += ['-Wl,-weak_library,' + str(ellekit)]
        argv += self.sdk_lib('bsm')
        argv += ['-framework', 'IOKit', '-framework', 'IOSurface']
        result = self.run(argv)
        if result.returncode != 0:
            self.failures.append(('libroothider link', result.stdout or ''))
            return False
        shutil.copy2(output, REPO / 'BaseBin/libroothider/libroothider.dylib')
        shutil.copy2(output, REPO / 'BaseBin/.build/libroothider.dylib')
        self.linked.append(str(output))
        print(f'   libroothider.dylib: {output.stat().st_size} bytes', flush=True)
        return True

    def build_libjailbreak(self):
        """Rebuild the *forked* libjailbreak (memory_hooks.h) on top of the prebuilt one.

        The macOS flow does this via `make -C BaseBin/libjailbreak`, which needs
        xcrun; here the same sources are compiled directly.  It must run after
        libroothider, because the image re-exports it.
        """
        print('== stage libjailbreak: BaseBin/libjailbreak', flush=True)
        src_dirs = [REPO / 'BaseBin/libjailbreak/src',
                    REPO / 'BaseBin/_external/modules/litehook/src']
        sources: list[Path] = []
        for directory in src_dirs:
            if directory.is_dir():
                sources += sorted(p for p in directory.rglob('*')
                                  if p.suffix in SOURCE_SUFFIXES and p.is_file())
        if not sources:
            self.failures.append(('libjailbreak', 'no sources found'))
            return False
        roothider = REPO / 'BaseBin/.build/libroothider.dylib'
        if not roothider.is_file():
            print('   libjailbreak needs libroothider.dylib first', flush=True)
            return False

        objects: list[Path] = []
        failed = 0
        for path in sources:
            out = WORK / 'obj' / 'libjailbreak' / (path.relative_to(REPO).as_posix().replace('/', '_') + '.o')
            out.parent.mkdir(parents=True, exist_ok=True)
            objects.append(out)
            language = SOURCE_SUFFIXES.get(path.suffix, 'c')
            argv = [self.cc] + self.base_flags(language) + [
                '-I', str(REPO / 'BaseBin/.include'),
                '-I', str(REPO / 'BaseBin/.include/libarchive'),
                '-I', str(REPO / 'BaseBin/_external/modules/litehook/src'),
                '-D', 'BUILD_STANDALONE=0',
                '-c', str(path), '-o', str(out)]
            result = self.run(argv)
            if result.returncode != 0:
                failed += 1
                self.failures.append((path.relative_to(REPO).as_posix(), result.stdout or ''))
        if failed:
            print(f'   libjailbreak compile failures: {failed}/{len(sources)}', flush=True)
            return False
        self.compiled += len(sources)

        output = WORK / 'lib' / 'libjailbreak.dylib'
        output.parent.mkdir(parents=True, exist_ok=True)
        argv = [self.cc] + self.base_flags('objc') + self.link_flags() + [
            '-dynamiclib',
            '-Wl,-install_name,@loader_path/libjailbreak.dylib',
            '-Wl,-headerpad,0x800',
            '-o', str(output)] + [str(o) for o in objects] + [
            '-framework', 'Foundation', '-framework', 'CoreServices',
            '-framework', 'Security', '-framework', 'IOKit',
            '-framework', 'IOSurface', '-framework', 'CoreGraphics',
            '-framework', 'ImageIO',
            '-F', str(REPO / 'BaseBin/_external/frameworks'),
            '-framework', 'IOMobileFramebuffer',
            '-L', str(REPO / 'BaseBin/.build'), '-lchoma',
            '-Wl,-reexport_library,' + str(roothider),
        ] + self.sdk_lib('archive') + self.sdk_lib('bsm') + ['-lMobileGestalt']
        result = self.run(argv)
        if result.returncode != 0:
            self.failures.append(('libjailbreak link', result.stdout or ''))
            return False
        shutil.copy2(output, REPO / 'BaseBin/libjailbreak/libjailbreak.dylib')
        shutil.copy2(output, REPO / 'BaseBin/.build/libjailbreak.dylib')
        self.linked.append(str(output))
        print(f'   libjailbreak.dylib: {output.stat().st_size} bytes', flush=True)
        return True

    def build_framework(self, name: str, plan: dict):
        source_dir, frameworks, libraries = FRAMEWORK_RECIPES[name]
        sources = self.sources_for(name, plan)
        if not sources:
            print(f'   {name}: no sources declared, emitting an empty image', flush=True)
        objects: list[Path] = []
        jobs_list = []
        for rel in sources:
            out = WORK / 'obj' / name / (rel.replace('/', '_') + '.o')
            extra = ['-I', str(REPO / 'Application' / source_dir)]
            objects.append(out)
            jobs_list.append((rel, out, extra))
        failures = self.compile_many(jobs_list)
        if failures:
            print(f'   {name}: {failures} compile failures', flush=True)
            return False
        if not objects:
            stub = WORK / 'obj' / name / 'empty.c'
            stub.parent.mkdir(parents=True, exist_ok=True)
            stub.write_text('int __r20_empty_image(void){return 0;}\n')
            argv = [self.cc] + self.base_flags('c') + ['-c', str(stub), '-o', str(stub.with_suffix('.o'))]
            result = self.run(argv)
            if result.returncode != 0:
                self.failures.append((f'{name} stub', result.stdout or ''))
                return False
            objects.append(stub.with_suffix('.o'))

        wrapper = WORK / 'frameworks' / f'{name}.framework'
        wrapper.mkdir(parents=True, exist_ok=True)
        binary = wrapper / name
        argv = [self.cc] + self.base_flags('objc') + self.link_flags() + [
            '-dynamiclib',
            '-Wl,-install_name,@rpath/%s.framework/%s' % (name, name),
            '-Wl,-headerpad,0x800',
            '-Wl,-rpath,@executable_path/Frameworks',
            '-Wl,-rpath,@loader_path/Frameworks',
            '-o', str(binary)] + [str(o) for o in objects] + [
            '-L', str(REPO / 'BaseBin/.build'), '-ljailbreak',
            '-framework', 'Foundation',
        ]
        for framework in frameworks:
            argv += ['-framework', framework]
        for library in libraries:
            argv += ['-l' + library]
        result = self.run(argv)
        if result.returncode != 0:
            self.failures.append((f'{name} link', result.stdout or ''))
            return False

        info_src = REPO / 'Application' / source_dir / 'Info.plist'
        if info_src.is_file():
            shutil.copy2(info_src, wrapper / 'Info.plist')
        self.linked.append(str(binary))
        print(f'   {name}.framework: {len(objects)} objects -> {binary.stat().st_size} bytes', flush=True)
        return True

    # License gate compiled into EDGRuntime.  These two files are intentionally
    # not listed in project.pbxproj (upstream Xcode project stays untouched), so
    # the Linux cross build appends them here.
    AUTH_SOURCES = ('ESPOverlay/Sources/SDAuthClient.mm',
                    'ESPOverlay/Protection/SDAuthProtectedCore.c')

    def build_app(self, plan: dict):
        sources = self.sources_for('Dopamine', plan)
        added = [rel for rel in self.AUTH_SOURCES if rel not in sources]
        sources += added
        if added:
            print(f'   + license gate: {", ".join(added)}', flush=True)
        auth_include = ['-I', str(REPO / 'Application/ESPOverlay'),
                        '-I', str(REPO / 'Application/ESPOverlay/Sources'),
                        '-I', str(REPO / 'Application/ESPOverlay/Protection')]
        print(f'== stage app: {len(sources)} translation units', flush=True)
        objects = []
        jobs_list = []
        for rel in sources:
            out = WORK / 'obj' / 'app' / (rel.replace('/', '_') + '.o')
            objects.append(out)
            extra = auth_include if rel in self.AUTH_SOURCES else None
            jobs_list.append((rel, out, extra))
        failures = self.compile_many(jobs_list)
        print(f'   compiled {len(sources) - failures}/{len(sources)}', flush=True)
        if failures:
            return False

        output = WORK / 'app' / APP_EXECUTABLE
        output.parent.mkdir(parents=True, exist_ok=True)
        argv = [self.cc] + self.base_flags('objc') + self.link_flags() + [
            '-o', str(output),
            '-Wl,-pie',
            '-Wl,-headerpad,0x1000',
            '-Wl,-dead_strip',
            '-Wl,-rpath,@executable_path/Frameworks',
        ] + [str(o) for o in objects] + [
            '-F', str(WORK / 'frameworks'),
            '-F', str(REPO / 'Application/RuntimeDependencies/Frameworks'),
            '-L', str(REPO / 'BaseBin/.build'),
            '-L', str(REPO / 'BaseBin/dopamine/external/lib'),
        ]
        for name in FRAMEWORK_TARGETS:
            argv += ['-framework', name]
        for framework in APP_FRAMEWORKS:
            argv += ['-framework', framework]
        argv += ['-framework', 'palera1n']
        for library in APP_DYLIBS:
            argv += ['-l' + library]
        for library in APP_LIBRARIES:
            argv += ['-l' + library]
        for rel in APP_STATIC_LIBS:
            candidate = REPO / rel
            if candidate.is_file():
                argv.append(str(candidate))
        for rel in APP_STUB_FRAMEWORKS:
            candidate = REPO / rel
            if candidate.is_file():
                argv.append(str(candidate))

        result = self.run(argv)
        if result.returncode != 0:
            self.failures.append(('EDGRuntime link', result.stdout or ''))
            print('   link failed', flush=True)
            return False
        print(f'   EDGRuntime: {output.stat().st_size} bytes', flush=True)
        self.linked.append(str(output))
        return True

    # ---------------------------------------------------------------- report
    def report(self) -> int:
        print('', flush=True)
        print(f'compiled objects : {self.compiled}', flush=True)
        print(f'linked images    : {len(self.linked)}', flush=True)
        print(f'failures         : {len(self.failures)}', flush=True)
        for rel, log in self.failures[:40]:
            print(f'--- FAIL {rel}', flush=True)
            lines = [ln for ln in log.splitlines() if ' error: ' in ln or 'error:' in ln or 'undefined' in ln]
            for line in (lines or log.splitlines())[-25:]:
                print('    ' + line[:400], flush=True)
        return 1 if self.failures else 0


def build_plan() -> dict[str, list[str]]:
    project = xproj.load(PROJECT)
    plan = {}
    for target in xproj.describe(project, None, None):
        sources: list[str] = []
        for phase in target['phases']:
            if phase['isa'] == 'PBXSourcesBuildPhase':
                for path in phase.get('sources', []):
                    if path.startswith('<'):
                        continue
                    if path not in sources:
                        sources.append(path)
        plan[target['name']] = sources
    return plan


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument('--sdk', default=os.environ.get('IOS_SDK', ''))
    parser.add_argument('--jobs', type=int, default=os.cpu_count() or 2)
    parser.add_argument('--cc', default=os.environ.get('CC', 'clang'))
    parser.add_argument('--ld', default=os.environ.get('LD64', ''))
    parser.add_argument('--stage', default='all',
                        choices=['deps', 'roothider', 'libjailbreak', 'frameworks', 'app', 'all'])
    parser.add_argument('--target', action='append', default=[])
    parser.add_argument('--keep-going', action='store_true')
    parser.add_argument('--verbose', action='store_true')
    args = parser.parse_args(argv)

    if args.stage in ('all', 'roothider', 'libjailbreak', 'frameworks', 'app') and not args.sdk:
        raise SystemExit('--sdk (or IOS_SDK) is required')
    sdk = Path(args.sdk) if args.sdk else Path('/nonexistent')
    if args.sdk and not sdk.is_dir():
        raise SystemExit(f'SDK not found: {sdk}')

    builder = Builder(sdk=sdk, jobs=args.jobs, cc=args.cc, ld=args.ld, verbose=args.verbose)
    print(f'SDK  : {sdk}', flush=True)
    print(f'CC   : {builder.cc}', flush=True)
    print(f'LD   : {builder.ld or "(clang default)"}', flush=True)
    print(f'JOBS : {builder.jobs}', flush=True)

    if args.stage in ('all', 'deps'):
        builder.stage_deps()

    plan = build_plan()
    print('plan : ' + ', '.join(f'{k}={len(v)}' for k, v in plan.items()), flush=True)

    ok = True
    if args.stage in ('all', 'roothider'):
        ok &= builder.build_libroothider() or args.keep_going
    if args.stage in ('all', 'libjailbreak'):
        ok &= builder.build_libjailbreak() or args.keep_going
    if args.stage in ('all', 'frameworks'):
        for name in (args.target or FRAMEWORK_TARGETS):
            ok &= builder.build_framework(name, plan) or args.keep_going
    if args.stage in ('all', 'app'):
        ok &= builder.build_app(plan) or args.keep_going

    status = builder.report()
    return status if not ok or status else 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))