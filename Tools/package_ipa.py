#!/usr/bin/env python3
"""Build the R20 IPA after applying the transport identity and Mach-O mapping."""

from pathlib import Path
import hashlib
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile


root = Path(__file__).resolve().parents[1]
build_root = root / "Build"
app = (
    Path(sys.argv[1]).resolve()
    if len(sys.argv) > 1
    else build_root / "r20-transport-derived/Build/Products/Release-iphoneos/SakuraRuntime.app"
)
output = (
    Path(sys.argv[2]).resolve()
    if len(sys.argv) > 2
    else root / "樱-R20-Transport.ipa"
)
ldid = Path(os.environ.get("SAKURA_LDID", str(root.parent / "Tools/ldid"))).resolve()
entitlements = root / "Application/Dopamine/Dopamine.entitlements"
sanitizer = root / "Tools/sanitize_transport_app.py"

if not ldid.is_file():
    raise SystemExit("Set SAKURA_LDID to an installed ldid executable")
if not app.is_dir():
    raise SystemExit(f"built app does not exist: {app}")

build_root.mkdir(exist_ok=True)
output.parent.mkdir(parents=True, exist_ok=True)

with tempfile.TemporaryDirectory(prefix="sakura-r20-package-", dir=build_root) as directory:
    stage = Path(directory)
    payload = stage / "Payload"
    payload.mkdir()
    destination = payload / "SakuraRuntime.app"
    subprocess.run(
        [
            sys.executable,
            str(sanitizer),
            str(app),
            str(destination),
            "--ldid",
            str(ldid),
            "--entitlements",
            str(entitlements),
        ],
        check=True,
    )

    info = plistlib.loads((destination / "Info.plist").read_bytes())
    executable = info["CFBundleExecutable"]
    assert executable == "SakuraRuntime"
    assert info["CFBundleIdentifier"] == "com.sakura.runtime.client"
    assert info["CFBundleDisplayName"] == "樱"
    assert info["CFBundleName"] == "樱"
    assert info["CFBundleShortVersionString"] == "3.3.16"
    assert info["CFBundleVersion"] == "346"

    entitlements_bytes = subprocess.check_output([str(ldid), "-e", str(destination / executable)])
    embedded = plistlib.loads(entitlements_bytes)
    assert embedded["application-identifier"] == "com.sakura.runtime.client"
    assert embedded["platform-application"] is True
    (root / "embedded-entitlements.plist").write_bytes(entitlements_bytes)

    temporary = stage / "package.ipa"
    subprocess.run(
        ["/usr/bin/zip", "-qry", str(temporary), "Payload", "-x", "*.DS_Store"],
        cwd=stage,
        check=True,
    )

    blocked_name = re.compile(
        r"dopamine|esponlypuretrolllive|libjailbreak|libroot|libkrw|roothide|"
        r"(?:^|/)kfd(?:\\.|/)|palera1n|bootstrap_|basebin|hikari|exploit_server",
        re.IGNORECASE,
    )
    with zipfile.ZipFile(temporary) as archive:
        assert archive.testzip() is None
        packed_info = plistlib.loads(archive.read("Payload/SakuraRuntime.app/Info.plist"))
        assert packed_info["CFBundleIdentifier"] == "com.sakura.runtime.client"
        assert archive.getinfo("Payload/SakuraRuntime.app/SakuraRuntime").file_size > 1_000_000
        blocked = [name for name in archive.namelist() if blocked_name.search(name)]
        if blocked:
            raise SystemExit("blocked transport names remain: " + ", ".join(blocked[:20]))

    shutil.move(temporary, output)

print("IPA PASS: R20 transport identity; Mach-O links repaired; nested code and app ad-hoc signed; ZIP CRC verified")
print("SHA256 " + hashlib.sha256(output.read_bytes()).hexdigest())
print(str(output))
