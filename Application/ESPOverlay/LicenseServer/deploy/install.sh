#!/usr/bin/env bash
set -euo pipefail

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  echo "run as root" >&2
  exit 1
fi

SOURCE_DIR="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
INSTALL_DIR="${AUTH_INSTALL_DIR:-/opt/esp-auth}"
CONFIG_DIR="${AUTH_CONFIG_DIR:-/etc/esp-auth}"
ENV_FILE="$CONFIG_DIR/esp-auth.env"
SERVICE_FILE=/etc/systemd/system/esp-auth.service
PUBLIC_IP="${AUTH_PUBLIC_IP:-107.151.233.149}"
PUBLIC_PORT="${AUTH_PUBLIC_PORT:-19089}"
PYTHON_STANDALONE_URL="${AUTH_PYTHON_STANDALONE_URL:-https://github.com/astral-sh/python-build-standalone/releases/download/20260825/cpython-3.11.16%2B20260825-x86_64-unknown-linux-gnu-install_only.tar.gz}"
if [[ -n "${AUTH_PYTHON_BIN:-}" ]]; then
  PYTHON_BIN="$AUTH_PYTHON_BIN"
elif [[ -x /opt/python311/bin/python ]]; then
  PYTHON_BIN=/opt/python311/bin/python
else
  PYTHON_BIN="$(command -v python3 || true)"
  if [[ -n "$PYTHON_BIN" ]]; then
    python_major_minor="$($PYTHON_BIN -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null || true)"
    if [[ "$python_major_minor" != 3.1[0-9] && "$python_major_minor" != 3.11 && "$python_major_minor" != 3.12 && "$python_major_minor" != 3.13 && "$python_major_minor" != 3.14 ]]; then
      PYTHON_BIN=""
    fi
  fi
  if [[ -z "$PYTHON_BIN" && "$(uname -m)" == "x86_64" && -x "$(command -v curl || true)" ]]; then
    standalone_root=/opt/python311
    standalone_archive="$(mktemp /tmp/cpython311.XXXXXX.tar.gz)"
    mkdir -p "$standalone_root"
    curl -fL --retry 2 --max-time 300 "$PYTHON_STANDALONE_URL" -o "$standalone_archive"
    tar -xzf "$standalone_archive" -C "$standalone_root" --strip-components=1
    rm -f "$standalone_archive"
    PYTHON_BIN="$standalone_root/bin/python"
  fi
fi
if [[ -z "$PYTHON_BIN" || ! -x "$PYTHON_BIN" ]]; then
  echo "Python >=3.10 runtime not found; set AUTH_PYTHON_BIN or install the standalone runtime" >&2
  exit 1
fi

case "$PYTHON_BIN" in
  /snap/*)
    SNAP_PYTHON=1
    # Strict snap confinement only permits application files in its common
    # data directory.  Keep the service isolated there while the normal
    # (non-snap) path retains /opt, /etc and /var/lib locations.
    SNAP_COMMON_DIR="${AUTH_SNAP_COMMON_DIR:-/root/snap/python38/common}"
    INSTALL_DIR="${AUTH_INSTALL_DIR:-$SNAP_COMMON_DIR/esp-auth}"
    CONFIG_DIR="${AUTH_CONFIG_DIR:-$SNAP_COMMON_DIR/esp-auth-config}"
    ENV_FILE="$CONFIG_DIR/esp-auth.env"
    DATA_DIR="${AUTH_DATA_DIR:-$SNAP_COMMON_DIR/esp-auth-data}"
    RUNTIME_DIR="${AUTH_RUNTIME_DIR:-$SNAP_COMMON_DIR/esp-auth-runtime}"
    SERVICE_USER=root
    SERVICE_GROUP=root
    INSTALL_GROUP=root
    PYTHON_EXEC="$PYTHON_BIN"
    ;;
  *)
    SNAP_PYTHON=0
    DATA_DIR="${AUTH_DATA_DIR:-/var/lib/esp-auth}"
    RUNTIME_DIR="$INSTALL_DIR/.venv"
    SERVICE_USER=esp-auth
    SERVICE_GROUP=esp-auth
    INSTALL_GROUP=esp-auth
    ;;
esac

if [[ "$SNAP_PYTHON" -eq 0 ]]; then
  getent group esp-auth >/dev/null 2>&1 || groupadd --system esp-auth
  id esp-auth >/dev/null 2>&1 || useradd --system --gid esp-auth --home-dir "$DATA_DIR" --shell /usr/sbin/nologin esp-auth
fi

install -d -m 0750 -o root -g "$INSTALL_GROUP" "$INSTALL_DIR" "$CONFIG_DIR"
if [[ "$SNAP_PYTHON" -eq 1 ]]; then
  install -d -m 0700 -o root -g root "$DATA_DIR" "$RUNTIME_DIR"
else
  install -d -m 0750 -o esp-auth -g esp-auth "$DATA_DIR"
fi

rsync -a --delete \
  --exclude '.venv' --exclude '.env' --exclude '__pycache__' --exclude '*.sqlite3*' \
  "$SOURCE_DIR/" "$INSTALL_DIR/"
chown -R root:"$INSTALL_GROUP" "$INSTALL_DIR"

if [[ "$SNAP_PYTHON" -eq 1 ]]; then
  install -d -m 0700 -o root -g root "$RUNTIME_DIR/vendor"
  "$PYTHON_BIN" -m pip install --disable-pip-version-check --no-cache-dir \
    --upgrade --target "$RUNTIME_DIR/vendor" -r "$INSTALL_DIR/requirements.txt"
  PYTHONPATH_VALUE="$INSTALL_DIR:$RUNTIME_DIR/vendor"
else
  "$PYTHON_BIN" -m venv --clear --system-site-packages "$RUNTIME_DIR"
  "$RUNTIME_DIR/bin/pip" install --disable-pip-version-check --no-cache-dir -r "$INSTALL_DIR/requirements.txt"
  PYTHON_EXEC="$RUNTIME_DIR/bin/python"
  PYTHONPATH_VALUE="$INSTALL_DIR"
fi

if [[ ! -f "$ENV_FILE" ]]; then
  ADMIN_PASSWORD="$("$PYTHON_BIN" - <<'PY'
import secrets
alphabet='ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%_-'
print(''.join(secrets.choice(alphabet) for _ in range(24)))
PY
)"
  TOKEN_PEPPER="$(openssl rand -base64 48 | tr -d '\n')"
  ADMIN_HASH="$(ADMIN_PASSWORD="$ADMIN_PASSWORD" "$PYTHON_BIN" - <<'PY'
import base64,hashlib,os,secrets
p=os.environ['ADMIN_PASSWORD'].encode(); salt=secrets.token_bytes(16); n=310000
d=hashlib.pbkdf2_hmac('sha256',p,salt,n)
enc=lambda b:base64.urlsafe_b64encode(b).rstrip(b'=').decode()
print(f'pbkdf2_sha256${n}${enc(salt)}${enc(d)}')
PY
)"
  cat >"$ENV_FILE" <<EOF
AUTH_DATA_DIR=$DATA_DIR
AUTH_DATABASE=$DATA_DIR/auth.sqlite3
AUTH_SIGNING_KEY=$DATA_DIR/response-signing-p256.pem
AUTH_TLS_CERT=$DATA_DIR/tls-cert.pem
AUTH_TLS_KEY=$DATA_DIR/tls-key.pem
AUTH_TOKEN_PEPPER=$TOKEN_PEPPER
AUTH_ADMIN_PASSWORD_HASH=$ADMIN_HASH
AUTH_APP_ID=com.cb.esponly
AUTH_PUBLIC_IP=$PUBLIC_IP
AUTH_PUBLIC_PORT=$PUBLIC_PORT
AUTH_REQUIRE_BUILD_HASH=1
AUTH_BIND_HOST=0.0.0.0
AUTH_BIND_PORT=19089
AUTH_CLOCK_SKEW=180
AUTH_NONCE_TTL=600
AUTH_LAUNCHER_TTL=900
AUTH_HUD_GRANT_TTL=30
AUTH_HUD_TICKET_TTL=90
AUTH_HUD_HEARTBEAT=20
AUTH_TRUST_PROXY_HEADERS=0
EOF
  chmod 0600 "$ENV_FILE"
  cat > /root/esp-auth-initial-credentials.txt <<EOF
Admin URL: https://$PUBLIC_IP:$PUBLIC_PORT/admin
Admin password: $ADMIN_PASSWORD
Generated: $(date -Is)
EOF
  chmod 0600 /root/esp-auth-initial-credentials.txt
fi

if [[ ! -f "$ENV_FILE" ]]; then
  echo "environment file creation failed" >&2
  exit 1
fi

if [[ ! -s "$DATA_DIR/tls-cert.pem" || ! -s "$DATA_DIR/tls-key.pem" ]]; then
  # Ubuntu 16.04 ships OpenSSL 1.0.2, which has no `req -addext` option.
  cert_config="$(mktemp "$DATA_DIR/openssl.XXXXXX.cnf")"
  chmod 0600 "$cert_config"
  cat >"$cert_config" <<EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no
[req_distinguished_name]
CN = $PUBLIC_IP
O = ESP Authorization
[v3_req]
subjectAltName = IP:$PUBLIC_IP
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
EOF
  openssl ecparam -name prime256v1 -genkey -noout -out "$DATA_DIR/tls-key.pem"
  openssl req -new -sha256 -key "$DATA_DIR/tls-key.pem" -out "$DATA_DIR/tls.csr" \
    -config "$cert_config"
  openssl x509 -req -sha256 -days 3650 -in "$DATA_DIR/tls.csr" \
    -signkey "$DATA_DIR/tls-key.pem" -extensions v3_req -extfile "$cert_config" \
    -out "$DATA_DIR/tls-cert.pem"
  rm -f "$DATA_DIR/tls.csr" "$cert_config"
  chmod 0600 "$DATA_DIR/tls-key.pem"
  chmod 0644 "$DATA_DIR/tls-cert.pem"
fi
if [[ "$SNAP_PYTHON" -eq 0 ]]; then
  chown -R esp-auth:esp-auth "$DATA_DIR"
else
  chown -R root:root "$DATA_DIR" "$RUNTIME_DIR"
fi
chown -R root:"$INSTALL_GROUP" "$INSTALL_DIR"
chmod -R o-rwx "$INSTALL_DIR"

sed -e "s#^User=.*#User=$SERVICE_USER#" \
  -e "s#^Group=.*#Group=$SERVICE_GROUP#" \
  -e "s#^WorkingDirectory=.*#WorkingDirectory=$INSTALL_DIR#" \
  -e "s#^EnvironmentFile=.*#EnvironmentFile=$ENV_FILE#" \
  -e "s#^ExecStart=.*#Environment=PYTHONPATH=$PYTHONPATH_VALUE\\nExecStart=$PYTHON_EXEC -m authserver.main#" \
  -e "s#^ProtectHome=.*#ProtectHome=false#" \
  -e "s#^ReadWritePaths=.*#ReadWritePaths=$DATA_DIR#" \
  "$INSTALL_DIR/deploy/esp-auth.service" > "$SERVICE_FILE"
chmod 0644 "$SERVICE_FILE"
systemctl daemon-reload
systemctl enable --now esp-auth.service

for _ in $(seq 1 30); do
  if curl -ksS --max-time 2 "https://127.0.0.1:$PUBLIC_PORT/v1/status" >/dev/null; then
    break
  fi
  sleep 1
done
systemctl is-active --quiet esp-auth.service
PYTHONPATH="$PYTHONPATH_VALUE" "$PYTHON_EXEC" "$INSTALL_DIR/tools/export_client_pins.py" \
  --env "$ENV_FILE" --host "$PUBLIC_IP" --port "$PUBLIC_PORT" \
  --output /root/esp-auth-client-pins.json
echo "credentials: /root/esp-auth-initial-credentials.txt"
