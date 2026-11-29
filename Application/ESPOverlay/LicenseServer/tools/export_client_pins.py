#!/usr/bin/env python3
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import serialization


def load_env(path: Path) -> dict[str, str]:
    result: dict[str, str] = {}
    for raw in path.read_text().splitlines():
        raw = raw.strip()
        if not raw or raw.startswith("#") or "=" not in raw:
            continue
        key, value = raw.split("=", 1)
        result[key] = value
    return result


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--env", type=Path, default=Path("/etc/esp-auth/esp-auth.env"))
    parser.add_argument("--host", default=os.environ.get("AUTH_PUBLIC_IP", "107.151.233.149"))
    parser.add_argument("--port", type=int)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    env = load_env(args.env)
    signing_key_path = Path(env.get("AUTH_SIGNING_KEY", "/var/lib/esp-auth/response-signing-p256.pem"))
    cert_path = Path(env.get("AUTH_TLS_CERT", "/var/lib/esp-auth/tls-cert.pem"))
    private_key = serialization.load_pem_private_key(signing_key_path.read_bytes(), None)
    public_x963 = private_key.public_key().public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)
    certificate = x509.load_pem_x509_certificate(cert_path.read_bytes())
    cert_der = certificate.public_bytes(serialization.Encoding.DER)
    cert_spki = certificate.public_key().public_bytes(
        serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
    port = args.port or int(env.get("AUTH_PUBLIC_PORT", env.get("AUTH_BIND_PORT", "19089")))
    result = {
        "endpoint": f"https://{args.host}:{port}",
        "response_signing": {
            "algorithm": "ECDSA_P256_SHA256_DER",
            "x963_base64": base64.b64encode(public_x963).decode(),
            "sha256_hex": hashlib.sha256(public_x963).hexdigest(),
            "kid": hashlib.sha256(public_x963).hexdigest()[:16],
        },
        "tls_pin": {
            "certificate_der_sha256_hex": hashlib.sha256(cert_der).hexdigest(),
            "certificate_der_sha256_base64": base64.b64encode(hashlib.sha256(cert_der).digest()).decode(),
            "spki_sha256_base64": base64.b64encode(hashlib.sha256(cert_spki).digest()).decode(),
        },
    }
    text = json.dumps(result, ensure_ascii=False, indent=2)
    if args.output:
        args.output.write_text(text + "\n")
    print(text)


if __name__ == "__main__":
    main()
