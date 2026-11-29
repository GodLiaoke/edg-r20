# LINUX-CROSS — building `EDG-R20.ipa` on `ubuntu-latest`

The account's macOS runners are not schedulable (every workflow that asks for
`macos-14` / `macos-latest` finishes in ~3 s with `steps=0` and a 22-byte log
archive). `ubuntu-latest` runs normally, so the R20 build is moved onto a Linux
toolchain:

| piece | macOS / Xcode | Linux cross |
| --- | --- | --- |
| compiler | `clang` from Xcode | `clang` 18 from apt |
| SDK | `xcodebuild -sdk iphoneos` | `iPhoneOS16.5.sdk` from [theos/sdks](https://github.com/theos/sdks/releases) |
| linker | `ld64` | `ld64.lld` from the `lld` package |
| asset catalog | `actool` (macOS only) | prebuilt `Assets.car` + `LaunchScreen.storyboardc` checked in under `Tools/linux_assets/` |
| Mach-O dependency edits | `install_name_tool` / `otool` | `Tools/macho_edit.py` (pure python) |
| signing | `ldid` + `codesign` | `ldid` (linux build, Procursus v2.1.5-procursus8) |
| archive | `/usr/bin/zip` | python `zipfile` |

Workflow: `.github/workflows/linux-cross.yml` (the macOS `sakura-ipa.yml` is
untouched).

## Tooling added

| file | purpose |
| --- | --- |
| `Tools/xcodeproj_sources.py` | parses `project.pbxproj` (quoted OpenStep dialect) and dumps every target's sources / flags, including Xcode-16 `PBXFileSystemSynchronizedRootGroup` folders |
| `Tools/build_linux.py` | compiles each target with `clang -target arm64-apple-ios15.0`, links with `ld64.lld`, builds `libroothider.dylib`, the nine exploit frameworks and `EDGRuntime` |
| `Tools/macho_edit.py` | `otool -L` / `install_name_tool -change` / `-id` replacement; grows or shrinks `LC_*_DYLIB` paths inside the linker's header padding |
| `Tools/package_linux.py` | assembles `EDGRuntime.app`, applies the R20 transport renames, signs with `ldid`, writes `dist/EDG-R20.ipa` |
| `Tools/linux_assets/` | `Assets.car` + `Base.lproj/LaunchScreen.storyboardc` taken from the last Xcode-built IPA (no `actool` on Linux) |

## Stage log

### Stage 0 — inventory (done, local)

* `Application/Dopamine.xcodeproj/project.pbxproj` contains 10 native targets:
  `Dopamine` (app, 83 sources) plus `Titan` (8), `momentarius` (4),
  `ClearSword` (0 in the sources phase — files live in an Xcode-16
  synchronized folder, 10 compilable units on disk), `DarkSword` (1),
  `badRecovery` (2), `dmaFail` (1), `kfd` (1), `multicast_bytecopy` (10),
  `weightBufs` (6).
* `libjailbreak.dylib` / `libchoma.dylib` / `libxpf.dylib` are *not* built here;
  `Tools/prepare_dependencies.py` extracts them from the official Dopamine
  3.0.12 IPA (works unchanged on Linux). `libroothider.dylib` is the only dylib
  that must be compiled (sakura sandbox policy).
* `libzstd` comes from a SwiftPM package on macOS; on Linux the checked-in
  `BaseBin/dopamine/external/lib/libzstd.a` is linked instead.
* The app target links `palera1n.framework` from
  `Application/RuntimeDependencies/Frameworks` (prebuilt, checked in).
* `install_name_tool -id`/`-change` in `sanitize_transport_app.py`: the
  prebuilt Xcode binaries carry 12–14 KB of header slack (first `__TEXT`
  section at file offset `0x4000`), so growing a load command in place is safe;
  our own links pass `-headerpad` so they behave the same.

### Stage 1 — feasibility (pending)

Filled in after the first `linux-cross` run: toolchain, SDK, single-TU compile.

### Stage 2 — full compile (pending)

### Stage 3 — resources / Info.plist (pending)

### Stage 4 — transport + signing (pending)

### Stage 5 — artifact (pending)