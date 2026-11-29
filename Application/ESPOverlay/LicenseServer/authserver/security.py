from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets
from pathlib import Path
from typing import Any

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def canonical_json(value: Any) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True,
                      separators=(",", ":")).encode("utf-8")


def keyed_hash(pepper: bytes, namespace: str, value: str) -> str:
    return hmac.new(pepper, f"{namespace}\0{value}".encode("utf-8"),
                    hashlib.sha256).hexdigest()


def normalize_license_code(code: str) -> str:
    return "".join(ch for ch in code.strip().upper() if ch.isalnum())


def mask_license_code(code: str) -> str:
    normalized = normalize_license_code(code)
    return f"****-{normalized[-4:]}" if len(normalized) >= 4 else "****"


def new_token(size: int = 32) -> str:
    return b64url(secrets.token_bytes(size))


def password_hash(password: str, *, salt: bytes | None = None,
                  iterations: int = 310_000) -> str:
    salt = salt or os.urandom(16)
    derived = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, iterations)
    return f"pbkdf2_sha256${iterations}${b64url(salt)}${b64url(derived)}"


def verify_password(password: str, encoded: str) -> bool:
    try:
        algorithm, iterations, salt_text, expected_text = encoded.split("$", 3)
        if algorithm != "pbkdf2_sha256":
            return False
        pad = lambda s: s + "=" * (-len(s) % 4)
        salt = base64.urlsafe_b64decode(pad(salt_text))
        expected = base64.urlsafe_b64decode(pad(expected_text))
        actual = hashlib.pbkdf2_hmac("sha256", password.encode(), salt,
                                     int(iterations))
        return hmac.compare_digest(actual, expected)
    except (TypeError, ValueError):
        return False


class ResponseSigner:
    def __init__(self, private_key_path: Path):
        private_key_path.parent.mkdir(parents=True, exist_ok=True)
        if private_key_path.exists():
            key = serialization.load_pem_private_key(private_key_path.read_bytes(), None)
            if not isinstance(key, ec.EllipticCurvePrivateKey):
                raise RuntimeError("response signing key is not an EC private key")
            self.key = key
        else:
            self.key = ec.generate_private_key(ec.SECP256R1())
            private_key_path.write_bytes(self.key.private_bytes(
                serialization.Encoding.PEM,
                serialization.PrivateFormat.PKCS8,
                serialization.NoEncryption(),
            ))
            os.chmod(private_key_path, 0o600)
        pub = self.key.public_key()
        self.public_x963 = pub.public_bytes(
            serialization.Encoding.X962,
            serialization.PublicFormat.UncompressedPoint,
        )
        self.kid = hashlib.sha256(self.public_x963).hexdigest()[:16]

    def envelope(self, payload: dict[str, Any]) -> dict[str, Any]:
        signature_der = self.key.sign(canonical_json(payload), ec.ECDSA(hashes.SHA256()))
        return {
            "alg": "ES256",
            "kid": self.kid,
            "payload": payload,
            "signature": b64url(signature_der),
        }

    def public_metadata(self) -> dict[str, str]:
        return {
            "alg": "ES256",
            "kid": self.kid,
            "public_key_x963_base64": base64.b64encode(self.public_x963).decode("ascii"),
            "public_key_sha256": hashlib.sha256(self.public_x963).hexdigest(),
        }

