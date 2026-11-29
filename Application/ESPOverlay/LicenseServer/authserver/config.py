from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path


def _required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"missing required environment variable: {name}")
    return value


def _bool(name: str, default: bool) -> bool:
    return os.environ.get(name, "1" if default else "0").strip().lower() in {
        "1", "true", "yes", "on"
    }


@dataclass(frozen=True)
class Settings:
    data_dir: Path
    database_path: Path
    private_key_path: Path
    certificate_path: Path
    certificate_key_path: Path
    token_pepper: bytes
    admin_password_hash: str
    app_id: str
    require_build_hash: bool
    request_clock_skew_seconds: int
    nonce_ttl_seconds: int
    launcher_ticket_ttl_seconds: int
    hud_grant_ttl_seconds: int
    hud_ticket_ttl_seconds: int
    hud_heartbeat_seconds: int
    bind_host: str
    bind_port: int
    trust_proxy_headers: bool
    card_category: str
    max_devices_per_card: int
    admin_api_token: str

    @classmethod
    def from_env(cls) -> "Settings":
        data_dir = Path(os.environ.get("AUTH_DATA_DIR", "/var/lib/esp-auth")).resolve()
        return cls(
            data_dir=data_dir,
            database_path=Path(os.environ.get("AUTH_DATABASE", data_dir / "auth.sqlite3")),
            private_key_path=Path(os.environ.get("AUTH_SIGNING_KEY", data_dir / "response-signing-p256.pem")),
            certificate_path=Path(os.environ.get("AUTH_TLS_CERT", data_dir / "tls-cert.pem")),
            certificate_key_path=Path(os.environ.get("AUTH_TLS_KEY", data_dir / "tls-key.pem")),
            token_pepper=_required("AUTH_TOKEN_PEPPER").encode("utf-8"),
            admin_password_hash=_required("AUTH_ADMIN_PASSWORD_HASH"),
            app_id=os.environ.get("AUTH_APP_ID", "com.cb.esponly"),
            require_build_hash=_bool("AUTH_REQUIRE_BUILD_HASH", True),
            request_clock_skew_seconds=int(os.environ.get("AUTH_CLOCK_SKEW", "180")),
            nonce_ttl_seconds=int(os.environ.get("AUTH_NONCE_TTL", "600")),
            launcher_ticket_ttl_seconds=int(os.environ.get("AUTH_LAUNCHER_TTL", "900")),
            hud_grant_ttl_seconds=int(os.environ.get("AUTH_HUD_GRANT_TTL", "30")),
            hud_ticket_ttl_seconds=int(os.environ.get("AUTH_HUD_TICKET_TTL", "90")),
            hud_heartbeat_seconds=int(os.environ.get("AUTH_HUD_HEARTBEAT", "20")),
            bind_host=os.environ.get("AUTH_BIND_HOST", "0.0.0.0"),
            bind_port=int(os.environ.get("AUTH_BIND_PORT", "19089")),
            trust_proxy_headers=_bool("AUTH_TRUST_PROXY_HEADERS", False),
            card_category=os.environ.get("AUTH_CARD_CATEGORY", "edg").strip().lower() or "edg",
            max_devices_per_card=max(1, int(os.environ.get("AUTH_MAX_DEVICES_PER_CARD", "1"))),
            admin_api_token=os.environ.get("AUTH_ADMIN_API_TOKEN", "").strip(),
        )
