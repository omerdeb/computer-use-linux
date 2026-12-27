#!/usr/bin/env bash
# Installs the Computer Use Linux HTTP adapter as a systemd user service.
#
#   deploy/install-service.sh                      localhost only (127.0.0.1:8788)
#   deploy/install-service.sh --host 0.0.0.0 --tls-cert C --tls-key K
#                                                  expose on network (token + TLS)
#   deploy/install-service.sh --uninstall          remove service (keeps token file)
#
# Token is generated in ~/.config/computer-use-linux/http.token (mode 600,
# readable only by you) so it never appears on the command line. Exposing over
# the network without TLS sends the token in plaintext — use an SSH tunnel instead:
#   ssh -N -L 8788:127.0.0.1:8788 user@this-host
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NAME=computer-use-linux-http
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/computer-use-linux"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
HOST=127.0.0.1 PORT=8788 CERT="" KEY="" UNINSTALL=0 START=1

die() { echo "error: $*" >&2; exit 1; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        --host) HOST="${2:?}"; shift 2 ;;
        --port) PORT="${2:?}"; shift 2 ;;
        --tls-cert) CERT="$(realpath "${2:?}")"; shift 2 ;;
        --tls-key) KEY="$(realpath "${2:?}")"; shift 2 ;;
        --uninstall) UNINSTALL=1; shift ;;
        --no-start) START=0; shift ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done

command -v systemctl >/dev/null || die "systemd not found; run the server manually: computer-use-linux-http"

if [[ $UNINSTALL == 1 ]]; then
    systemctl --user disable --now "$NAME.service" 2>/dev/null || true
    rm -f "$UNIT_DIR/$NAME.service" "$CONF/http.env"
    systemctl --user daemon-reload
    echo "✓ $NAME removed (token file kept: $CONF/http.token)"
    exit 0
fi

[[ "$PORT" =~ ^[0-9]+$ ]] && (( PORT > 0 && PORT < 65536 )) || die "invalid port: $PORT"
[[ -n "$CERT" && -z "$KEY" || -z "$CERT" && -n "$KEY" ]] && die "--tls-cert and --tls-key must be provided together"
for f in "$CERT" "$KEY"; do [[ -z "$f" || -r "$f" ]] || die "not readable: $f"; done
PY="$(command -v python3)" || die "python3 not found"

umask 077
mkdir -p "$CONF" "$UNIT_DIR"
if [[ ! -s "$CONF/http.token" ]]; then
    "$PY" "$ROOT/adapters/http/server.py" --gen-token > "$CONF/http.token"
    echo "✓ generated new token: $CONF/http.token"
fi
chmod 600 "$CONF/http.token"
{
    echo "CUL_HOST=$HOST"
    echo "CUL_PORT=$PORT"
    echo "CUL_TOKEN_FILE=$CONF/http.token"
    [[ -n "$CERT" ]] && echo "CUL_TLS_CERT=$CERT" && echo "CUL_TLS_KEY=$KEY"
    true
} > "$CONF/http.env"

umask 022
sed -e "s|@ROOT@|$ROOT|g" -e "s|@PYTHON@|$PY|g" "$ROOT/deploy/$NAME.service" \
    > "$UNIT_DIR/$NAME.service"
systemctl --user daemon-reload
echo "✓ unit installed: $UNIT_DIR/$NAME.service"

if [[ $START == 1 ]]; then
    systemctl --user enable --now "$NAME.service" >/dev/null 2>&1
    systemctl --user restart "$NAME.service"
    for _ in $(seq 30); do
        systemctl --user is-active --quiet "$NAME.service" && \
            curl -fsk "http${CERT:+s}://127.0.0.1:$PORT/health" >/dev/null 2>&1 && break
        sleep 0.3
    done
    if ! curl -fsk "http${CERT:+s}://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
        journalctl --user -u "$NAME" -n 20 --no-pager >&2 || true
        die "service not responding (see log above)"
    fi
    echo "✓ running: http${CERT:+s}://$HOST:$PORT  (starts automatically on login)"
    echo "  test: curl${CERT:+ -k} -H \"Authorization: Bearer \$(cat $CONF/http.token)\" http${CERT:+s}://127.0.0.1:$PORT/caps"
fi
