"""Bridge: claim a license code that lives in the PHP card system's MySQL.

The PHP site (ios.ouovo.cc) owns card issuance for every app.  This module
lets the EDG authorization service accept those cards without duplicating the
card inventory: on first activation the MySQL row is mirrored into the auth
service's SQLite `licenses` table, keyed by the same peppered hash.

Failure policy: a database problem must never silently grant access, so any
exception is reported to the caller as `BridgeError` and the request is
rejected as LICENSE_NOT_FOUND.
"""
from __future__ import annotations

import time
from typing import Any, Callable

import pymysql

PERM = 4102444800

MYSQL = dict(
    host='127.0.0.1',
    port=3306,
    user='ios_ouovo',
    password='Ouo3Card2026x9',
    database='ios_ouovo',
    charset='utf8mb4',
    autocommit=True,
    connect_timeout=5,
    read_timeout=5,
)


class BridgeError(Exception):
    pass


def _conn():
    return pymysql.connect(**MYSQL)


def normalise(code: str) -> str:
    return ''.join(ch for ch in code.strip().upper() if ch.isalnum())


def lookup_card(code: str, category: str) -> dict[str, Any] | None:
    """Return the card row for this app category, or None."""
    wanted = normalise(code)
    if not wanted:
        return None
    sql = ("SELECT id, code, status, expire_at, category, tier, note, ban_reason "
           "FROM cards WHERE REPLACE(REPLACE(code,'-',''),' ','')=%s "
           "AND category=%s LIMIT 1")
    try:
        with _conn() as conn, conn.cursor(pymysql.cursors.DictCursor) as cur:
            cur.execute(sql, (wanted, category))
            return cur.fetchone()
    except pymysql.MySQLError as exc:
        raise BridgeError('mysql: %s' % exc)


def card_to_license(card: dict[str, Any]) -> dict[str, Any]:
    status = int(card.get('status') or 0)
    expires = card.get('expire_at')
    expires_at = int(expires) if expires not in (None, '', 'NULL') else PERM
    if expires_at == 0:
        expires_at = PERM
    revoked = status == 2
    return {
        'status': 'revoked' if revoked else 'active',
        'expires_at': expires_at,
        'note': (card.get('note') or '')[:200],
        'max_devices': 1,
        'tier': card.get('tier') or 'pro',
        'card_id': int(card['id']),
    }


def claim(conn, code: str, *, keyed_hash: Callable[[], str], category: str,
          max_devices: int = 1) -> dict[str, Any] | None:
    """Mirror a MySQL card into SQLite licenses; return the SQLite row or None."""
    card = lookup_card(code, category)
    if not card:
        return None
    info = card_to_license(card)
    now = int(time.time())
    existing = conn.execute('SELECT * FROM licenses WHERE code_hash=?',
                            (keyed_hash(),)).fetchone()
    if existing:
        # keep the auth service as source of truth for revocation/expiry overrides
        return existing
    cursor = conn.execute(
        """INSERT INTO licenses(code_hash,code_mask,note,status,expires_at,
                                max_devices,created_at,updated_at)
           VALUES(?,?,?,?,?,?,?,?)""",
        (keyed_hash(), '****-' + normalise(code)[-4:], info['note'],
         info['status'], info['expires_at'], max_devices, now, now))
    row_id = cursor.lastrowid
    row = conn.execute('SELECT * FROM licenses WHERE id=?', (row_id,)).fetchone()
    return row


def list_apps() -> list[dict[str, Any]]:
    sql = "SELECT app_id,name,category,active FROM apps ORDER BY created_at,app_id"
    try:
        with _conn() as conn, conn.cursor(pymysql.cursors.DictCursor) as cur:
            cur.execute(sql)
            return list(cur.fetchall())
    except pymysql.MySQLError as exc:
        raise BridgeError('mysql: %s' % exc)