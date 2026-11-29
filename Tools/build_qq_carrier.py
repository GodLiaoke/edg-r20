#!/usr/bin/env python3
"""Wrap an IPA in an AES-256 ZIP and optional raw split volumes for transport."""

from __future__ import annotations

import argparse
import hashlib
import tempfile
from pathlib import Path

import pyzipper


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def build(input_file: Path, output_dir: Path, password: str, volume_mib: int) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)
    archive = output_dir / "SakuraPack-R20.aes.zip"
    if archive.exists():
        raise SystemExit(f"output already exists: {archive}")

    input_hash = sha256(input_file)
    instructions = (
        "R20 transport package\n"
        "1. Extract this AES archive with the separately supplied password.\n"
        "2. Rename Document.dat to SakuraRuntime-3.3.16.ipa.\n"
        f"3. Verify SHA-256: {input_hash}\n"
    ).encode("utf-8")

    with pyzipper.AESZipFile(
        archive,
        "w",
        compression=pyzipper.ZIP_STORED,
        encryption=pyzipper.WZ_AES,
    ) as zipped:
        zipped.setpassword(password.encode("utf-8"))
        zipped.setencryption(pyzipper.WZ_AES, nbits=256)
        zipped.writestr("README.txt", instructions)
        zipped.write(input_file, "Document.dat")

    volume_size = volume_mib * 1024 * 1024
    parts: list[Path] = []
    with archive.open("rb") as source:
        index = 1
        while True:
            block = source.read(volume_size)
            if not block:
                break
            part = output_dir / f"SakuraPack-R20.zip.{index:03d}"
            if part.exists():
                raise SystemExit(f"output already exists: {part}")
            part.write_bytes(block)
            parts.append(part)
            index += 1

    with tempfile.TemporaryDirectory(prefix="sakura-qq-carrier-") as directory:
        joined = Path(directory) / "joined.zip"
        with joined.open("wb") as destination:
            for part in parts:
                destination.write(part.read_bytes())
        if sha256(joined) != sha256(archive):
            raise SystemExit("split/join verification failed")
        with pyzipper.AESZipFile(joined) as zipped:
            zipped.setpassword(password.encode("utf-8"))
            payload = zipped.read("Document.dat")
        if hashlib.sha256(payload).hexdigest() != input_hash:
            raise SystemExit("decrypted payload hash mismatch")

    checksum_file = output_dir / "SHA256SUMS.txt"
    lines = [f"{sha256(archive)}  {archive.name}"]
    lines.extend(f"{sha256(part)}  {part.name}" for part in parts)
    lines.append(f"{input_hash}  SakuraRuntime-3.3.16.ipa")
    checksum_file.write_text("\n".join(lines) + "\n", encoding="utf-8")

    print("QQ CARRIER PASS")
    print("ENCRYPTION=AES-256")
    print("INNER_NAME=Document.dat")
    print(f"ARCHIVE={archive}")
    print(f"ARCHIVE_SHA256={sha256(archive)}")
    print(f"PARTS={len(parts)}")
    for part in parts:
        print(f"PART={part.name} SIZE={part.stat().st_size} SHA256={sha256(part)}")
    print(f"PAYLOAD_SHA256={input_hash}")
    print("DECRYPT_VERIFY=PASS")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("input_file", type=Path)
    parser.add_argument("output_dir", type=Path)
    parser.add_argument("--password", required=True)
    parser.add_argument("--volume-mib", type=int, default=19)
    args = parser.parse_args()
    if not args.input_file.is_file():
        raise SystemExit(f"missing input: {args.input_file}")
    if not 1 <= args.volume_mib <= 100:
        raise SystemExit("volume size must be between 1 and 100 MiB")
    build(
        args.input_file.resolve(),
        args.output_dir.resolve(),
        args.password,
        args.volume_mib,
    )


if __name__ == "__main__":
    main()
