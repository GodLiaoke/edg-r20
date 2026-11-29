from __future__ import annotations

import base64
import hashlib
import json
import time

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

from authserver.app import app, db, register_active_build, settings, signer
from authserver.security import canonical_json, keyed_hash, normalize_license_code


client = TestClient(app)


def signed(response):
    body = response.json()
    signature = body["signature"] + "=" * (-len(body["signature"]) % 4)
    signer.key.public_key().verify(base64.urlsafe_b64decode(signature),
                                   canonical_json(body["payload"]),
                                   ec.ECDSA(hashes.SHA256()))
    return body["payload"]


def post(path, body):
    response = client.post(path, json=body)
    payload = signed(response)
    return response.status_code, payload


def nonce():
    nonce.counter += 1
    return f"nonce-{nonce.counter:020d}"
nonce.counter = 0


def base(device="device-0000000000000001"):
    return {
        "device_id": device,
        "nonce": nonce(),
        "client_time": int(time.time()),
        "app_id": settings.app_id,
        "app_version": "3.2.0",
        "build": "320",
        "binary_hash": "a" * 64,
    }


def setup_module():
    now = int(time.time())
    with db.connection() as conn:
        conn.execute("DELETE FROM audit_logs")
        conn.execute("DELETE FROM hud_grants")
        conn.execute("DELETE FROM tickets")
        conn.execute("DELETE FROM devices")
        conn.execute("DELETE FROM licenses")
        conn.execute("DELETE FROM app_builds")
        conn.execute("DELETE FROM request_nonces")
        conn.execute("INSERT INTO app_builds(app_id,version,build,binary_hash,active,created_at) VALUES(?,?,?,?,1,?)",
                     (settings.app_id, "3.2.0", "320", "a" * 64, now))
        conn.execute("INSERT INTO licenses(code_hash,code_mask,note,expires_at,max_devices,created_at,updated_at) VALUES(?,?,?,?,?,?,?)",
                     (keyed_hash(settings.token_pepper, "license", normalize_license_code("DS-TEST-TEST-TEST-0001")),
                      "****-0001", "test", now + 86400, 1, now, now))


def test_full_one_time_grant_and_rotating_heartbeat():
    activate = {**base(), "license_code":"DS-TEST-TEST-TEST-0001",
                "app_id":settings.app_id, "app_version":"3.2.0", "build":"320",
                "binary_hash":"a"*64, "device_label":"test"}
    status, activation = post("/v1/activate", activate)
    assert status == 200 and activation["ok"]
    assert activation["scope"] == "launcher"
    assert activation["bundle_id"] == settings.app_id
    assert activation["build"] == "320"
    assert activation["binary_sha256"] == "a" * 64
    launcher = activation["data"]["launcher_ticket"]

    status, grant_response = post("/v1/hud/grant", {
        **base(), "launcher_ticket":launcher, "parent_pid":100})
    assert status == 200
    assert grant_response["scope"] == "hud_grant"
    assert grant_response["binary_sha256"] == "a" * 64
    grant = grant_response["data"]["hud_grant"]

    authorize_body = {**base(), "grant":grant, "parent_pid":100, "child_pid":101}
    status, authorization = post("/v1/hud/authorize", authorize_body)
    assert status == 200
    assert authorization["scope"] == "hud"
    assert authorization["binary_sha256"] == "a" * 64
    hud = authorization["data"]["hud_ticket"]

    status, reused = post("/v1/hud/authorize", {**authorize_body, **base()})
    assert status == 403 and reused["code"] == "HUD_GRANT_INVALID"

    status, heartbeat = post("/v1/hud/heartbeat", {
        **base(), "hud_ticket":hud, "sequence":1})
    assert status == 200
    assert heartbeat["scope"] == "hud"
    assert heartbeat["binary_sha256"] == "a" * 64
    rotated = heartbeat["data"]["hud_ticket"]
    assert rotated != hud

    status, old_reuse = post("/v1/hud/heartbeat", {
        **base(), "hud_ticket":hud, "sequence":2})
    assert status == 403 and old_reuse["code"] == "HUD_TICKET_INVALID"


def test_invalid_build_is_signed_integrity_failure():
    submitted_code = "DS-TEST-TEST-TEST-0001"
    status, result = post("/v1/activate", {
        **base("device-0000000000000002"), "license_code":submitted_code,
        "app_id":settings.app_id, "app_version":"3.2.0", "build":"320",
        "binary_hash":"b"*64, "device_label":"test"})
    assert status == 403
    assert result["code"] == "BUILD_REJECTED"
    assert result["integrity_failure"] is True
    with db.connection() as conn:
        audit_row = conn.execute(
            "SELECT event,ok,request_id,detail FROM audit_logs "
            "WHERE request_id=?", (result["request_id"],)
        ).fetchone()
    assert audit_row is not None
    assert audit_row["event"] == "api_error" and audit_row["ok"] == 0
    assert '"code":"BUILD_REJECTED"' in audit_row["detail"]
    assert '"binary_hash":"' + "b" * 64 + '"' in audit_row["detail"]
    assert submitted_code not in audit_row["detail"]
    assert "****-0001" in audit_row["detail"]


def test_ticket_chain_rejects_build_switch():
    activation_request = {
        **base(),
        "license_code": "DS-TEST-TEST-TEST-0001",
        "device_label": "build-switch",
    }
    status, activation = post("/v1/activate", activation_request)
    assert status == 200

    status, rejected = post("/v1/hud/grant", {
        **base(),
        "binary_hash": "b" * 64,
        "launcher_ticket": activation["launcher_ticket"],
        "parent_pid": 200,
    })
    assert status == 403
    assert rejected["code"] == "BUILD_REJECTED"
    assert rejected["integrity_failure"] is True


def test_build_registration_rotates_hash_and_reactivates_retired_row():
    version = "3.2.2"
    build = "322"
    first_hash = "c" * 64
    second_hash = "d" * 64
    now = int(time.time())

    with db.transaction(immediate=True) as conn:
        register_active_build(conn, app_id=settings.app_id, version=version,
                              build=build, binary_hash=first_hash,
                              created_at=now)
    with db.transaction(immediate=True) as conn:
        register_active_build(conn, app_id=settings.app_id, version=version,
                              build=build, binary_hash=second_hash.upper(),
                              created_at=now + 1)
    with db.connection() as conn:
        rows = conn.execute(
            """SELECT binary_hash,active FROM app_builds
               WHERE app_id=? AND version=? AND build=?
               ORDER BY binary_hash""",
            (settings.app_id, version, build),
        ).fetchall()
    assert [(row["binary_hash"], row["active"]) for row in rows] == [
        (first_hash, 0),
        (second_hash, 1),
    ]

    # Selecting a previously retired artifact must reactivate the existing row
    # rather than being swallowed by the app_builds UNIQUE constraint.
    with db.transaction(immediate=True) as conn:
        register_active_build(conn, app_id=settings.app_id, version=version,
                              build=build, binary_hash=first_hash,
                              created_at=now + 2)
    with db.connection() as conn:
        rows = conn.execute(
            """SELECT binary_hash,active FROM app_builds
               WHERE app_id=? AND version=? AND build=?
               ORDER BY binary_hash""",
            (settings.app_id, version, build),
        ).fetchall()
        active_count = conn.execute(
            """SELECT COUNT(*) FROM app_builds
               WHERE app_id=? AND version=? AND build=? AND active=1""",
            (settings.app_id, version, build),
        ).fetchone()[0]
    assert [(row["binary_hash"], row["active"]) for row in rows] == [
        (first_hash, 1),
        (second_hash, 0),
    ]
    assert active_count == 1
