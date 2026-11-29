from __future__ import annotations

import hashlib
import hmac
import html
import json
import logging
import secrets
import sqlite3
import threading
import time
import uuid
from collections import defaultdict, deque
from typing import Any
from urllib.parse import parse_qs

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import HTMLResponse, JSONResponse, RedirectResponse
from pydantic import BaseModel, Field

from .config import Settings
from .database import Database
from . import mysql_bridge
from .security import (ResponseSigner, keyed_hash, mask_license_code,
                       new_token, normalize_license_code, verify_password)


settings = Settings.from_env()
db = Database(settings.database_path)
signer = ResponseSigner(settings.private_key_path)
app = FastAPI(title="ESP Only Authorization", version="1.0.0",
              docs_url=None, redoc_url=None, openapi_url=None)
logger = logging.getLogger("esp_auth")


class APIError(Exception):
    def __init__(self, status: int, code: str, message: str,
                 *, integrity_failure: bool = False):
        self.status = status
        self.code = code
        self.message = message
        self.integrity_failure = integrity_failure


class RateLimiter:
    def __init__(self):
        self.lock = threading.Lock()
        self.events: dict[str, deque[float]] = defaultdict(deque)

    def check(self, key: str, limit: int, window: int) -> None:
        now = time.monotonic()
        with self.lock:
            bucket = self.events[key]
            while bucket and bucket[0] <= now - window:
                bucket.popleft()
            if len(bucket) >= limit:
                raise APIError(429, "RATE_LIMITED", "请求过于频繁，请稍后重试")
            bucket.append(now)


rate_limiter = RateLimiter()


class BaseRequest(BaseModel):
    device_id: str = Field(min_length=16, max_length=256)
    nonce: str = Field(min_length=16, max_length=128)
    client_time: int


class BuildBoundRequest(BaseRequest):
    app_id: str = Field(min_length=3, max_length=128)
    app_version: str = Field(min_length=1, max_length=32)
    build: str = Field(min_length=1, max_length=32)
    binary_hash: str = Field(min_length=16, max_length=128)


class ActivateRequest(BuildBoundRequest):
    license_code: str = Field(min_length=8, max_length=128)
    device_label: str = Field(default="", max_length=80)


class GrantRequest(BuildBoundRequest):
    launcher_ticket: str = Field(min_length=32, max_length=256)
    parent_pid: int = Field(ge=1, le=2_147_483_647)


class AuthorizeHUDRequest(BuildBoundRequest):
    grant: str = Field(min_length=32, max_length=256)
    parent_pid: int = Field(ge=1, le=2_147_483_647)
    child_pid: int = Field(ge=1, le=2_147_483_647)


class HUDHeartbeatRequest(BuildBoundRequest):
    hud_ticket: str = Field(min_length=32, max_length=256)
    sequence: int = Field(ge=1, le=9_223_372_036_854_775_807)


def now_ts() -> int:
    return int(time.time())


def remote_ip(request: Request) -> str:
    if settings.trust_proxy_headers:
        forwarded = request.headers.get("x-forwarded-for", "").split(",")[0].strip()
        if forwarded:
            return forwarded[:80]
    return (request.client.host if request.client else "")[:80]


def request_id(request: Request) -> str:
    return getattr(request.state, "request_id", uuid.uuid4().hex)


def payload(ok: bool, code: str, message: str, data: dict[str, Any] | None,
            req_id: str, *, integrity_failure: bool = False) -> dict[str, Any]:
    return {
        "ok": ok,
        "code": code,
        "message": message,
        "data": data or {},
        "server_time": now_ts(),
        "request_id": req_id,
        "integrity_failure": integrity_failure,
    }


def signed_response(req_id: str, *, ok: bool, code: str, message: str,
                    data: dict[str, Any] | None = None, status: int = 200,
                    integrity_failure: bool = False,
                    auth_claims: dict[str, Any] | None = None) -> JSONResponse:
    response_payload = payload(ok, code, message, data, req_id,
                               integrity_failure=integrity_failure)
    if auth_claims:
        response_payload.update(auth_claims)
    body = signer.envelope(response_payload)
    return JSONResponse(body, status_code=status,
                        headers={"Cache-Control": "no-store",
                                 "X-Content-Type-Options": "nosniff"})


@app.middleware("http")
async def request_context(request: Request, call_next):
    request.state.request_id = uuid.uuid4().hex
    return await call_next(request)


@app.exception_handler(APIError)
async def api_error_handler(request: Request, exc: APIError):
    # Endpoint transactions intentionally roll back on APIError.  Persist the
    # rejection after that rollback so build/hash mismatches remain observable
    # without logging a plaintext activation code or device identifier.
    context = getattr(request.state, "auth_context", {})
    detail_fields = {
        "code": exc.code,
        "path": request.url.path,
        "app_version": str(context.get("app_version", ""))[:32],
        "build": str(context.get("build", ""))[:32],
        "binary_hash": str(context.get("binary_hash", ""))[:128].lower(),
        "license_mask": str(context.get("license_mask", ""))[:32],
    }
    detail = json.dumps(detail_fields, ensure_ascii=False,
                        separators=(",", ":"))
    try:
        audit("api_error", False, request, request_id(request), detail=detail)
    except Exception:
        logger.exception("AUTH_API_ERROR_AUDIT_FAILED request_id=%s",
                         request_id(request))
    logger.warning("AUTH_API_ERROR request_id=%s remote_ip=%s detail=%s",
                   request_id(request), remote_ip(request), detail)
    return signed_response(request_id(request), ok=False, code=exc.code,
                           message=exc.message, status=exc.status,
                           integrity_failure=exc.integrity_failure)


@app.exception_handler(RequestValidationError)
async def validation_error_handler(request: Request, exc: RequestValidationError):
    return signed_response(request_id(request), ok=False, code="INVALID_REQUEST",
                           message="请求字段格式错误", status=422)


@app.exception_handler(Exception)
async def unhandled_error_handler(request: Request, exc: Exception):
    return signed_response(request_id(request), ok=False, code="SERVER_ERROR",
                           message="服务器内部错误", status=500)


def audit(event: str, ok: bool, req: Request, req_id: str,
          *, license_id: int | None = None, device_id: int | None = None,
          detail: str = "", conn: sqlite3.Connection | None = None) -> None:
    values = (now_ts(), event, 1 if ok else 0, license_id, device_id,
              remote_ip(req), req_id, detail[:500])
    sql = """INSERT INTO audit_logs
             (created_at,event,ok,license_id,device_id,remote_ip,request_id,detail)
             VALUES (?,?,?,?,?,?,?,?)"""
    if conn is not None:
        conn.execute(sql, values)
    else:
        with db.connection() as local:
            local.execute(sql, values)


def validate_fresh_request(conn: sqlite3.Connection, scope: str,
                           device_id: str, nonce: str, client_time: int) -> str:
    now = now_ts()
    if abs(now - client_time) > settings.request_clock_skew_seconds:
        raise APIError(400, "CLOCK_SKEW", "设备时间偏差过大")
    device_hash = keyed_hash(settings.token_pepper, "device", device_id)
    nonce_hash = keyed_hash(settings.token_pepper, "nonce", f"{scope}:{device_hash}:{nonce}")
    conn.execute("DELETE FROM request_nonces WHERE expires_at < ?", (now,))
    try:
        conn.execute("INSERT INTO request_nonces(nonce_hash,scope,expires_at) VALUES(?,?,?)",
                     (nonce_hash, scope, now + settings.nonce_ttl_seconds))
    except sqlite3.IntegrityError:
        raise APIError(409, "REPLAY_DETECTED", "重复请求已拦截",
                       integrity_failure=True)
    return device_hash


def response_claims(*, scope: str, nonce: str, device_id: str,
                    issued_at: int, expires_at: int, app_id: str,
                    app_version: str, build: str, binary_hash: str) -> dict[str, Any]:
    return {
        "iss": "sjz-license",
        "aud": f"esp-ds-v{build}",
        "scope": scope,
        "nonce": nonce,
        "device_id": device_id,
        "bundle_id": app_id,
        "build": build,
        "binary_sha256": binary_hash.lower(),
        "iat": issued_at,
        "exp": expires_at,
    }


def active_build_for_ticket_or_error(conn: sqlite3.Connection,
                                     app_build_id: int | None,
                                     body: BuildBoundRequest):
    """Bind a request to the active build recorded on its ticket.

    The database row is the sole source used for successful response claims.
    """
    if app_build_id is None:
        raise APIError(403, "BUILD_REJECTED", "客户端构建绑定缺失",
                       integrity_failure=True)
    row = conn.execute(
        "SELECT * FROM app_builds WHERE id=? AND active=1", (app_build_id,)
    ).fetchone()
    if not row:
        raise APIError(403, "BUILD_REJECTED", "客户端构建已停用",
                       integrity_failure=True)
    supplied = (body.app_id, body.app_version, body.build,
                body.binary_hash.lower())
    expected = (row["app_id"], row["version"], row["build"],
                row["binary_hash"].lower())
    if supplied != expected:
        raise APIError(403, "BUILD_REJECTED", "客户端完整性校验失败",
                       integrity_failure=True)
    return row


def register_active_build(conn: sqlite3.Connection, *, app_id: str,
                          version: str, build: str, binary_hash: str,
                          created_at: int) -> None:
    """Make one exact hash the active artifact for a version/build tuple.

    ``app_builds`` intentionally retains old rows for ticket/audit history.  A
    new registration therefore retires the previous hash instead of deleting
    it.  The upsert is important when an operator selects a hash that already
    exists but was retired: ``INSERT OR IGNORE`` would leave that row inactive
    and every matching client would continue to receive ``BUILD_REJECTED``.

    The caller must hold a write transaction so retiring the old row and
    activating the selected row are one atomic operation.
    """
    normalized_hash = binary_hash.strip().lower()
    conn.execute(
        """UPDATE app_builds SET active=0
           WHERE app_id=? AND version=? AND build=? AND active<>0""",
        (app_id, version, build),
    )
    conn.execute(
        """INSERT INTO app_builds
           (app_id,version,build,binary_hash,active,created_at)
           VALUES(?,?,?,?,1,?)
           ON CONFLICT(app_id,version,build,binary_hash) DO UPDATE SET
             active=1, created_at=excluded.created_at""",
        (app_id, version, build, normalized_hash, created_at),
    )


def active_license_or_error(conn: sqlite3.Connection, license_id: int):
    row = conn.execute("SELECT * FROM licenses WHERE id=?", (license_id,)).fetchone()
    if not row or row["status"] != "active":
        raise APIError(403, "LICENSE_REVOKED", "激活码已停用")
    if row["expires_at"] <= now_ts():
        raise APIError(403, "LICENSE_EXPIRED", "激活码已到期")
    return row


def active_device_or_error(conn: sqlite3.Connection, device_id: int,
                           expected_device_hash: str):
    row = conn.execute("SELECT * FROM devices WHERE id=?", (device_id,)).fetchone()
    if not row or row["revoked_at"] is not None or not hmac.compare_digest(
            row["device_hash"], expected_device_hash):
        raise APIError(403, "DEVICE_REJECTED", "设备授权状态无效",
                       integrity_failure=True)
    return row


@app.get("/v1/status")
async def status(request: Request):
    return signed_response(request_id(request), ok=True, code="OK", message="在线",
                           data={"service": "edg-auth", "version": "1.0.0",
                                 "kid": signer.kid})


@app.post("/v1/admin/build")
async def register_build_endpoint(request: Request):
    """CI hook: register the exact Mach-O digest produced by a build.

    Without a matching active row every activation is rejected with
    BUILD_REJECTED, so the build pipeline calls this right after packaging.
    """
    if not settings.admin_api_token:
        raise APIError(404, "NOT_FOUND", "接口未启用")
    if not hmac.compare_digest(request.headers.get("x-edg-admin-token", ""),
                               settings.admin_api_token):
        raise APIError(403, "ADMIN_FORBIDDEN", "管理令牌无效")
    try:
        body = await request.json()
    except Exception:
        raise APIError(400, "INVALID_REQUEST", "请求格式错误")
    if not isinstance(body, dict):
        raise APIError(400, "INVALID_REQUEST", "请求格式错误")
    app_id = str(body.get("app_id", "")).strip()[:128]
    version = str(body.get("version", "")).strip()[:32]
    build = str(body.get("build", "")).strip()[:32]
    binary_hash = str(body.get("binary_hash", "")).strip().lower()[:128]
    if not app_id or not version or not build or len(binary_hash) < 16:
        raise APIError(400, "INVALID_REQUEST", "缺少字段")
    now = now_ts()
    with db.transaction(immediate=True) as conn:
        conn.execute(
            """UPDATE app_builds SET active=0
               WHERE app_id=? AND version=? AND build=? AND active<>0""",
            (app_id, version, build))
        conn.execute(
            """INSERT INTO app_builds(app_id,version,build,binary_hash,active,created_at)
               VALUES(?,?,?,?,1,?)
               ON CONFLICT(app_id,version,build,binary_hash) DO UPDATE SET
                 active=1, created_at=excluded.created_at""",
            (app_id, version, build, binary_hash, now))
        row = conn.execute(
            """SELECT * FROM app_builds WHERE app_id=? AND version=? AND build=?
               AND binary_hash=?""", (app_id, version, build, binary_hash)).fetchone()
    return JSONResponse({"ok": True, "id": row["id"], "app_id": app_id,
                         "version": version, "build": build,
                         "binary_hash": binary_hash, "active": bool(row["active"])},
                        headers={"Cache-Control": "no-store"})


@app.post("/v1/activate")
async def activate(body: ActivateRequest, request: Request):
    req_id = request_id(request)
    normalized_for_log = normalize_license_code(body.license_code)
    request.state.auth_context = {
        "app_version": body.app_version,
        "build": body.build,
        "binary_hash": body.binary_hash,
        "license_mask": mask_license_code(normalized_for_log),
    }
    rate_limiter.check(f"activate:{remote_ip(request)}", 12, 60)
    normalized = normalized_for_log
    if len(normalized) < 12:
        raise APIError(400, "INVALID_LICENSE", "激活码格式错误")
    if body.app_id != settings.app_id:
        audit("activate", False, request, req_id, detail="app-id-mismatch")
        raise APIError(403, "APP_REJECTED", "客户端标识校验失败",
                       integrity_failure=True)
    license_hash = keyed_hash(settings.token_pepper, "license", normalized)
    launcher_ticket = new_token()
    launcher_hash = keyed_hash(settings.token_pepper, "ticket", launcher_ticket)
    now = now_ts()
    with db.transaction(immediate=True) as conn:
        device_hash = validate_fresh_request(conn, "activate", body.device_id,
                                             body.nonce, body.client_time)
        license_row = conn.execute("SELECT * FROM licenses WHERE code_hash=?",
                                   (license_hash,)).fetchone()
        if not license_row:
            # Card inventory lives in the PHP card system (MySQL `cards`).
            # Mirror the code on first use so revocation/expiry stay auditable
            # in this service while issuance stays in one place.
            try:
                license_row = mysql_bridge.claim(
                    conn, normalized,
                    keyed_hash=lambda: keyed_hash(settings.token_pepper,
                                                  "license", normalized),
                    category=settings.card_category,
                    max_devices=settings.max_devices_per_card)
            except mysql_bridge.BridgeError as exc:
                logger.error("CARD_BRIDGE_FAILED %s", exc)
                audit("activate", False, request, req_id,
                      detail="card-bridge-failed", conn=conn)
                raise APIError(503, "CARD_SERVICE_UNAVAILABLE", "卡密服务暂不可用")
        if not license_row:
            audit("activate", False, request, req_id, detail="license-not-found", conn=conn)
            raise APIError(403, "LICENSE_NOT_FOUND", "激活码不存在")
        active_license_or_error(conn, license_row["id"])
        build_row = conn.execute(
            """SELECT * FROM app_builds WHERE app_id=? AND version=? AND build=?
               AND binary_hash=? AND active=1""",
            (body.app_id, body.app_version, body.build, body.binary_hash.lower()),
        ).fetchone()
        if not build_row:
            audit("activate", False, request, req_id, license_id=license_row["id"],
                  detail="build-hash-mismatch", conn=conn)
            raise APIError(403, "BUILD_REJECTED", "客户端完整性校验失败",
                           integrity_failure=True)
        device_row = conn.execute(
            "SELECT * FROM devices WHERE license_id=? AND device_hash=?",
            (license_row["id"], device_hash),
        ).fetchone()
        if device_row and device_row["revoked_at"] is not None:
            raise APIError(403, "DEVICE_REVOKED", "此设备已停用")
        if not device_row:
            count = conn.execute(
                "SELECT COUNT(*) FROM devices WHERE license_id=? AND revoked_at IS NULL",
                (license_row["id"],),
            ).fetchone()[0]
            if count >= license_row["max_devices"]:
                raise APIError(403, "DEVICE_LIMIT", "此激活码设备数量已满")
            cursor = conn.execute(
                """INSERT INTO devices(license_id,device_hash,label,first_seen_at,last_seen_at)
                   VALUES(?,?,?,?,?)""",
                (license_row["id"], device_hash, body.device_label, now, now),
            )
            device_id = cursor.lastrowid
        else:
            device_id = device_row["id"]
            conn.execute("UPDATE devices SET last_seen_at=?,label=? WHERE id=?",
                         (now, body.device_label or device_row["label"], device_id))
        conn.execute(
            "UPDATE tickets SET revoked_at=? WHERE kind='launcher' AND device_id=? AND revoked_at IS NULL",
            (now, device_id),
        )
        conn.execute(
            """INSERT INTO tickets(kind,token_hash,license_id,device_id,app_build_id,
               issued_at,expires_at) VALUES('launcher',?,?,?,?,?,?)""",
            (launcher_hash, license_row["id"], device_id,
             build_row["id"] if build_row else None, now,
             min(now + settings.launcher_ticket_ttl_seconds, license_row["expires_at"])),
        )
        audit("activate", True, request, req_id, license_id=license_row["id"],
              device_id=device_id, detail=body.app_version + "/" + body.build, conn=conn)
    launcher_expires_at = min(now + settings.launcher_ticket_ttl_seconds,
                              license_row["expires_at"])
    claims = response_claims(
        scope="launcher", nonce=body.nonce, device_id=body.device_id,
        issued_at=now, expires_at=launcher_expires_at,
        app_id=build_row["app_id"], app_version=build_row["version"],
        build=build_row["build"], binary_hash=build_row["binary_hash"])
    claims.update({"launcher_ticket": launcher_ticket,
                   "launcher_expires_at": launcher_expires_at,
                   "license_expires_at": license_row["expires_at"],
                   "license_mask": license_row["code_mask"],
                   "license_label": license_row["code_mask"]})
    return signed_response(req_id, ok=True, code="ACTIVATED", message="激活成功",
                           data={
                               "launcher_ticket": launcher_ticket,
                               "launcher_expires_at": launcher_expires_at,
                               "license_expires_at": license_row["expires_at"],
                               "license_mask": license_row["code_mask"],
                           }, auth_claims=claims)


@app.post("/v1/hud/grant")
async def hud_grant(body: GrantRequest, request: Request):
    req_id = request_id(request)
    rate_limiter.check(f"grant:{remote_ip(request)}", 30, 60)
    launcher_hash = keyed_hash(settings.token_pepper, "ticket", body.launcher_ticket)
    grant = new_token()
    grant_hash = keyed_hash(settings.token_pepper, "grant", grant)
    now = now_ts()
    with db.transaction(immediate=True) as conn:
        device_hash = validate_fresh_request(conn, "hud-grant", body.device_id,
                                             body.nonce, body.client_time)
        ticket = conn.execute(
            "SELECT * FROM tickets WHERE token_hash=? AND kind='launcher'",
            (launcher_hash,),
        ).fetchone()
        if not ticket or ticket["revoked_at"] is not None or ticket["expires_at"] <= now:
            raise APIError(403, "LAUNCHER_TICKET_INVALID", "启动授权已失效",
                           integrity_failure=True)
        build_row = active_build_for_ticket_or_error(
            conn, ticket["app_build_id"], body)
        license_row = active_license_or_error(conn, ticket["license_id"])
        active_device_or_error(conn, ticket["device_id"], device_hash)
        conn.execute(
            """UPDATE hud_grants SET used_at=? WHERE launcher_ticket_id=?
               AND used_at IS NULL""", (now, ticket["id"]),
        )
        expires_at = min(now + settings.hud_grant_ttl_seconds,
                         ticket["expires_at"], license_row["expires_at"])
        conn.execute(
            """INSERT INTO hud_grants(grant_hash,launcher_ticket_id,license_id,
               device_id,issued_at,expires_at,parent_pid) VALUES(?,?,?,?,?,?,?)""",
            (grant_hash, ticket["id"], ticket["license_id"], ticket["device_id"],
             now, expires_at, body.parent_pid),
        )
        audit("hud-grant", True, request, req_id, license_id=ticket["license_id"],
              device_id=ticket["device_id"], detail=f"parent={body.parent_pid}", conn=conn)
    claims = response_claims(
        scope="hud_grant", nonce=body.nonce, device_id=body.device_id,
        issued_at=now, expires_at=expires_at,
        app_id=build_row["app_id"], app_version=build_row["version"],
        build=build_row["build"], binary_hash=build_row["binary_hash"])
    claims.update({"grant": grant, "hud_grant": grant, "single_use": True})
    return signed_response(req_id, ok=True, code="HUD_GRANT_ISSUED", message="悬浮启动授权已签发",
                           data={"hud_grant": grant, "expires_at": expires_at,
                                 "single_use": True}, auth_claims=claims)


@app.post("/v1/hud/authorize")
async def hud_authorize(body: AuthorizeHUDRequest, request: Request):
    req_id = request_id(request)
    rate_limiter.check(f"authorize:{remote_ip(request)}", 30, 60)
    grant_hash = keyed_hash(settings.token_pepper, "grant", body.grant)
    hud_ticket = new_token()
    hud_hash = keyed_hash(settings.token_pepper, "ticket", hud_ticket)
    now = now_ts()
    with db.transaction(immediate=True) as conn:
        device_hash = validate_fresh_request(conn, "hud-authorize", body.device_id,
                                             body.nonce, body.client_time)
        grant = conn.execute(
            """SELECT g.*,t.app_build_id AS launcher_app_build_id
               FROM hud_grants g JOIN tickets t ON t.id=g.launcher_ticket_id
               WHERE g.grant_hash=? AND t.kind='launcher'""",
            (grant_hash,),
        ).fetchone()
        if not grant or grant["expires_at"] <= now or grant["used_at"] is not None:
            raise APIError(403, "HUD_GRANT_INVALID", "悬浮启动授权无效或已使用",
                           integrity_failure=True)
        build_row = active_build_for_ticket_or_error(
            conn, grant["launcher_app_build_id"], body)
        if grant["parent_pid"] and grant["parent_pid"] != body.parent_pid:
            raise APIError(403, "PROCESS_BINDING_FAILED", "父进程绑定校验失败",
                           integrity_failure=True)
        active_license_or_error(conn, grant["license_id"])
        active_device_or_error(conn, grant["device_id"], device_hash)
        updated = conn.execute(
            """UPDATE hud_grants SET used_at=?,child_pid=?,parent_pid=?
               WHERE id=? AND used_at IS NULL AND expires_at>?""",
            (now, body.child_pid, body.parent_pid, grant["id"], now),
        )
        if updated.rowcount != 1:
            raise APIError(409, "HUD_GRANT_RACE", "悬浮启动授权已被使用",
                           integrity_failure=True)
        expires_at = min(now + settings.hud_ticket_ttl_seconds,
                         conn.execute("SELECT expires_at FROM licenses WHERE id=?",
                                      (grant["license_id"],)).fetchone()[0])
        conn.execute(
            """INSERT INTO tickets(kind,token_hash,license_id,device_id,app_build_id,
               issued_at,expires_at) VALUES('hud',?,?,?,?,?,?)""",
            (hud_hash, grant["license_id"], grant["device_id"],
             build_row["id"], now, expires_at),
        )
        audit("hud-authorize", True, request, req_id, license_id=grant["license_id"],
              device_id=grant["device_id"],
              detail=f"parent={body.parent_pid};child={body.child_pid}", conn=conn)
    claims = response_claims(
        scope="hud", nonce=body.nonce, device_id=body.device_id,
        issued_at=now, expires_at=expires_at,
        app_id=build_row["app_id"], app_version=build_row["version"],
        build=build_row["build"], binary_hash=build_row["binary_hash"])
    claims.update({"hud_ticket": hud_ticket,
                   "heartbeat_after": settings.hud_heartbeat_seconds})
    return signed_response(req_id, ok=True, code="HUD_AUTHORIZED", message="悬浮授权成功",
                           data={"hud_ticket": hud_ticket, "expires_at": expires_at,
                                 "heartbeat_after": settings.hud_heartbeat_seconds},
                           auth_claims=claims)


@app.post("/v1/hud/heartbeat")
async def hud_heartbeat(body: HUDHeartbeatRequest, request: Request):
    req_id = request_id(request)
    rate_limiter.check(f"heartbeat:{remote_ip(request)}", 120, 60)
    old_hash = keyed_hash(settings.token_pepper, "ticket", body.hud_ticket)
    next_ticket = new_token()
    next_hash = keyed_hash(settings.token_pepper, "ticket", next_ticket)
    now = now_ts()
    with db.transaction(immediate=True) as conn:
        device_hash = validate_fresh_request(conn, "hud-heartbeat", body.device_id,
                                             body.nonce, body.client_time)
        current = conn.execute(
            "SELECT * FROM tickets WHERE token_hash=? AND kind='hud'", (old_hash,)
        ).fetchone()
        if not current or current["revoked_at"] is not None or current["expires_at"] <= now:
            raise APIError(403, "HUD_TICKET_INVALID", "悬浮会话已失效",
                           integrity_failure=True)
        build_row = active_build_for_ticket_or_error(
            conn, current["app_build_id"], body)
        license_row = active_license_or_error(conn, current["license_id"])
        active_device_or_error(conn, current["device_id"], device_hash)
        if body.sequence <= current["last_sequence"]:
            raise APIError(409, "SEQUENCE_REPLAY", "心跳序列重复",
                           integrity_failure=True)
        expires_at = min(now + settings.hud_ticket_ttl_seconds,
                         license_row["expires_at"])
        cursor = conn.execute(
            """INSERT INTO tickets(kind,token_hash,license_id,device_id,app_build_id,
               issued_at,expires_at,last_sequence) VALUES('hud',?,?,?,?,?,?,?)""",
            (next_hash, current["license_id"], current["device_id"],
             current["app_build_id"], now, expires_at, body.sequence),
        )
        updated = conn.execute(
            """UPDATE tickets SET revoked_at=?,replaced_by=?,last_sequence=?
               WHERE id=? AND revoked_at IS NULL""",
            (now, cursor.lastrowid, body.sequence, current["id"]),
        )
        if updated.rowcount != 1:
            raise APIError(409, "HEARTBEAT_RACE", "悬浮会话已轮换",
                           integrity_failure=True)
        conn.execute("UPDATE devices SET last_seen_at=? WHERE id=?",
                     (now, current["device_id"]))
        audit("hud-heartbeat", True, request, req_id,
              license_id=current["license_id"], device_id=current["device_id"],
              detail=f"seq={body.sequence}", conn=conn)
    claims = response_claims(
        scope="hud", nonce=body.nonce, device_id=body.device_id,
        issued_at=now, expires_at=expires_at,
        app_id=build_row["app_id"], app_version=build_row["version"],
        build=build_row["build"], binary_hash=build_row["binary_hash"])
    claims.update({"hud_ticket": next_ticket,
                   "heartbeat_after": settings.hud_heartbeat_seconds,
                   "sequence": body.sequence})
    return signed_response(req_id, ok=True, code="HUD_HEARTBEAT_OK", message="会话有效",
                           data={"hud_ticket": next_ticket, "expires_at": expires_at,
                                 "heartbeat_after": settings.hud_heartbeat_seconds,
                                 "sequence": body.sequence}, auth_claims=claims)


def parse_form(raw: bytes) -> dict[str, str]:
    parsed = parse_qs(raw.decode("utf-8", "replace"), keep_blank_values=True)
    return {key: values[-1] for key, values in parsed.items()}


def session_for(request: Request):
    token = request.cookies.get("esp_admin", "")
    if not token:
        return None
    token_hash = keyed_hash(settings.token_pepper, "admin-session", token)
    with db.connection() as conn:
        row = conn.execute(
            "SELECT * FROM admin_sessions WHERE token_hash=? AND expires_at>?",
            (token_hash, now_ts()),
        ).fetchone()
    return row


def require_admin(request: Request):
    row = session_for(request)
    if not row:
        raise APIError(401, "ADMIN_LOGIN_REQUIRED", "请先登录")
    return row


def require_csrf(form: dict[str, str], session) -> None:
    supplied = keyed_hash(settings.token_pepper, "csrf", form.get("csrf", ""))
    if not hmac.compare_digest(supplied, session["csrf_hash"]):
        raise APIError(403, "CSRF_REJECTED", "页面令牌已失效")


STYLE = """
<style>
*{box-sizing:border-box}body{margin:0;background:#07101d;color:#dbeafe;font:14px -apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif}.wrap{max-width:1180px;margin:32px auto;padding:0 20px}h1{font-size:25px;margin:0 0 6px}.muted{color:#7890aa}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:14px;margin:22px 0}.card{background:#0d1a2b;border:1px solid #1f3651;border-radius:14px;padding:18px}.big{font-size:28px;font-weight:700;color:#5ee0aa}input,select,button{border:1px solid #294867;background:#0a1524;color:#eef6ff;border-radius:9px;padding:10px 12px}button{background:#157758;border:0;font-weight:700;cursor:pointer}.danger{background:#a53242}.row{display:flex;gap:9px;flex-wrap:wrap;align-items:center}table{width:100%;border-collapse:collapse;background:#0d1a2b;border-radius:12px;overflow:hidden}th,td{text-align:left;padding:11px;border-bottom:1px solid #1d324a}th{color:#81a3c6}.ok{color:#5ee0aa}.bad{color:#ff7c8a}.code{font:600 16px ui-monospace,monospace;color:#ffd479}.section{margin-top:24px}a{color:#71c7ff}form{margin:0}.login{max-width:390px;margin:15vh auto}.login input{width:100%;margin:12px 0}.login button{width:100%}
</style>
"""


@app.get("/edg-admin", response_class=HTMLResponse)
async def admin_home(request: Request):
    session = session_for(request)
    if not session:
        return HTMLResponse(STYLE + """<div class=\"login card\"><h1>EDG 授权控制台</h1>
        <div class=muted>EDG 授权服务</div><form method=post action=/edg-admin/login>
        <input type=password name=password placeholder=\"管理密码\" autofocus required>
        <button>登录</button></form></div>""")
    with db.connection() as conn:
        stats = {
            "有效卡密": conn.execute("SELECT COUNT(*) FROM licenses WHERE status='active' AND expires_at>?", (now_ts(),)).fetchone()[0],
            "绑定设备": conn.execute("SELECT COUNT(*) FROM devices WHERE revoked_at IS NULL").fetchone()[0],
            "HUD 会话": conn.execute("SELECT COUNT(*) FROM tickets WHERE kind='hud' AND revoked_at IS NULL AND expires_at>?", (now_ts(),)).fetchone()[0],
            "今日请求": conn.execute("SELECT COUNT(*) FROM audit_logs WHERE created_at>?", (now_ts()-86400,)).fetchone()[0],
        }
        licenses = conn.execute("""SELECT l.*,COUNT(d.id) device_count FROM licenses l
                                  LEFT JOIN devices d ON d.license_id=l.id AND d.revoked_at IS NULL
                                  GROUP BY l.id ORDER BY l.id DESC LIMIT 100""").fetchall()
        builds = conn.execute("SELECT * FROM app_builds ORDER BY id DESC LIMIT 30").fetchall()
        logs = conn.execute("SELECT * FROM audit_logs ORDER BY id DESC LIMIT 80").fetchall()
    csrf = new_token(18)
    csrf_hash = keyed_hash(settings.token_pepper, "csrf", csrf)
    with db.connection() as conn:
        conn.execute("UPDATE admin_sessions SET csrf_hash=? WHERE token_hash=?",
                     (csrf_hash, session["token_hash"]))
    cards = "".join(f"<div class=card><div class=muted>{html.escape(k)}</div><div class=big>{v}</div></div>" for k,v in stats.items())
    license_rows = "".join(
        f"<tr><td>{row['id']}</td><td class=code>{html.escape(row['code_mask'])}</td>"
        f"<td class={'ok' if row['status']=='active' and row['expires_at']>now_ts() else 'bad'}>{html.escape(row['status'])}</td>"
        f"<td>{time.strftime('%Y-%m-%d %H:%M', time.localtime(row['expires_at']))}</td>"
        f"<td>{row['device_count']}/{row['max_devices']}</td><td>{html.escape(row['note'])}</td>"
        f"<td><form method=post action=/edg-admin/license/action><input type=hidden name=csrf value='{csrf}'><input type=hidden name=id value='{row['id']}'>"
        f"<button name=action value=reset>解绑设备</button> <button class=danger name=action value={'revoke' if row['status']=='active' else 'enable'}>{'停用' if row['status']=='active' else '启用'}</button></form></td></tr>"
        for row in licenses)
    build_rows = "".join(
        f"<tr><td>{html.escape(row['version'])}</td><td>{html.escape(row['build'])}</td><td class=code>{html.escape(row['binary_hash'][:18])}…</td><td>{'启用' if row['active'] else '停用'}</td></tr>"
        for row in builds)
    log_rows = "".join(
        f"<tr><td>{time.strftime('%m-%d %H:%M:%S', time.localtime(row['created_at']))}</td><td>{html.escape(row['event'])}</td><td class={'ok' if row['ok'] else 'bad'}>{'成功' if row['ok'] else '失败'}</td><td>{html.escape(row['remote_ip'])}</td><td>{html.escape(row['detail'])}</td></tr>"
        for row in logs)
    body = f"""{STYLE}<div class=wrap><h1>EDG 授权控制台</h1><div class=muted>卡密 · 设备 · 构建完整性 · HUD 会话</div>
    <div class=grid>{cards}</div>
    <div class='card section'><h2>生成卡密</h2><form class=row method=post action=/edg-admin/license/create>
    <input type=hidden name=csrf value='{csrf}'><input type=number name=count min=1 max=100 value=1 title=数量>
    <input type=number name=days min=1 max=3650 value=30 title=有效天数><input type=number name=max_devices min=1 max=20 value=1 title=设备数>
    <input name=note maxlength=80 placeholder=备注><button>生成</button></form></div>
    <div class='section'><h2>卡密库</h2><table><tr><th>ID</th><th>卡密</th><th>状态</th><th>到期</th><th>设备</th><th>备注</th><th>操作</th></tr>{license_rows}</table></div>
    <div class='card section'><h2>登记客户端构建</h2><form class=row method=post action=/edg-admin/build/create><input type=hidden name=csrf value='{csrf}'>
    <input name=version placeholder=版本 required><input name=build placeholder=Build required><input name=binary_hash minlength=16 maxlength=128 placeholder='可执行文件完整性 SHA-256' required><button>登记</button></form></div>
    <div class=section><h2>允许的构建</h2><table><tr><th>版本</th><th>Build</th><th>摘要</th><th>状态</th></tr>{build_rows}</table></div>
    <div class=section><h2>最近事件</h2><table><tr><th>时间</th><th>事件</th><th>结果</th><th>IP</th><th>详情</th></tr>{log_rows}</table></div></div>"""
    return HTMLResponse(body, headers={"Cache-Control": "no-store"})


@app.post("/edg-admin/login")
async def admin_login(request: Request):
    rate_limiter.check(f"admin-login:{remote_ip(request)}", 8, 300)
    form = parse_form(await request.body())
    if not verify_password(form.get("password", ""), settings.admin_password_hash):
        return HTMLResponse(STYLE + "<div class='login card'><h1>登录失败</h1><a href=/admin>返回</a></div>", status_code=403)
    token = new_token()
    csrf = new_token(18)
    now = now_ts()
    with db.connection() as conn:
        conn.execute("DELETE FROM admin_sessions WHERE expires_at<?", (now,))
        conn.execute("INSERT INTO admin_sessions VALUES(?,?,?,?)", (
            keyed_hash(settings.token_pepper, "admin-session", token),
            keyed_hash(settings.token_pepper, "csrf", csrf), now, now + 8 * 3600))
    response = RedirectResponse("/edg-admin", status_code=303)
    response.set_cookie("esp_admin", token, max_age=8 * 3600, httponly=True,
                        secure=True, samesite="strict", path="/edg-admin")
    return response


def generated_code() -> str:
    alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    groups = ["".join(secrets.choice(alphabet) for _ in range(4)) for _ in range(4)]
    return "DS-" + "-".join(groups)


@app.post("/edg-admin/license/create", response_class=HTMLResponse)
async def admin_license_create(request: Request):
    session = require_admin(request)
    form = parse_form(await request.body())
    require_csrf(form, session)
    count = max(1, min(100, int(form.get("count", "1"))))
    days = max(1, min(3650, int(form.get("days", "30"))))
    max_devices = max(1, min(20, int(form.get("max_devices", "1"))))
    note = form.get("note", "")[:80]
    now = now_ts()
    codes: list[str] = []
    with db.transaction(immediate=True) as conn:
        while len(codes) < count:
            code = generated_code()
            try:
                conn.execute("""INSERT INTO licenses(code_hash,code_mask,note,expires_at,
                              max_devices,created_at,updated_at) VALUES(?,?,?,?,?,?,?)""",
                             (keyed_hash(settings.token_pepper, "license", normalize_license_code(code)),
                              mask_license_code(code), note, now + days * 86400,
                              max_devices, now, now))
                codes.append(code)
            except sqlite3.IntegrityError:
                continue
    shown = "<br>".join(html.escape(code) for code in codes)
    return HTMLResponse(STYLE + f"<div class='login card'><h1>卡密已生成</h1><p class=muted>完整卡密仅在这里显示一次</p><div class=code>{shown}</div><p><a href=/admin>返回控制台</a></p></div>", headers={"Cache-Control":"no-store"})


@app.post("/edg-admin/license/action")
async def admin_license_action(request: Request):
    session = require_admin(request)
    form = parse_form(await request.body())
    require_csrf(form, session)
    license_id = int(form.get("id", "0"))
    action = form.get("action", "")
    now = now_ts()
    with db.transaction(immediate=True) as conn:
        if action == "reset":
            conn.execute("UPDATE devices SET revoked_at=? WHERE license_id=? AND revoked_at IS NULL", (now, license_id))
            conn.execute("UPDATE tickets SET revoked_at=? WHERE license_id=? AND revoked_at IS NULL", (now, license_id))
        elif action in {"revoke", "enable"}:
            status_value = "revoked" if action == "revoke" else "active"
            conn.execute("UPDATE licenses SET status=?,updated_at=? WHERE id=?", (status_value, now, license_id))
            if action == "revoke":
                conn.execute("UPDATE tickets SET revoked_at=? WHERE license_id=? AND revoked_at IS NULL", (now, license_id))
        else:
            raise APIError(400, "INVALID_ACTION", "操作无效")
    return RedirectResponse("/edg-admin", status_code=303)


@app.post("/edg-admin/build/create")
async def admin_build_create(request: Request):
    session = require_admin(request)
    form = parse_form(await request.body())
    require_csrf(form, session)
    version = form.get("version", "")[:32]
    build = form.get("build", "")[:32]
    binary_hash = form.get("binary_hash", "").strip().lower()[:128]
    if len(version) < 1 or len(build) < 1 or len(binary_hash) < 16:
        raise APIError(400, "INVALID_BUILD", "构建信息格式错误")
    with db.transaction(immediate=True) as conn:
        register_active_build(conn, app_id=settings.app_id, version=version,
                              build=build, binary_hash=binary_hash,
                              created_at=now_ts())
    return RedirectResponse("/edg-admin", status_code=303)
