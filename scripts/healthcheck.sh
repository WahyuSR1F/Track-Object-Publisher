#!/usr/bin/env bash
# =============================================================================
# healthcheck.sh — Socket-Level Health Check for Track Publisher (WebSocket)
# =============================================================================
# Verifies that the WebSocket service is alive by:
#   1. Attempting a TCP connection to the application port
#   2. Performing a WebSocket upgrade handshake verification
#   3. Handling timeouts gracefully
#
# Exit Codes:
#   0 — Service is healthy (port open & responding)
#   1 — Service is unhealthy (connection refused, timeout, or handshake fail)
#
# Usage:
#   ./healthcheck.sh [host] [port] [timeout_seconds]
#
# Environment Variables (fallback):
#   WS_HOST          — Target host (default: 127.0.0.1)
#   WS_PORT          — Target port (default: 8765)
#   HC_TIMEOUT       — Connection timeout in seconds (default: 5)
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
readonly HOST="${1:-${WS_HOST:-127.0.0.1}}"
readonly PORT="${2:-${WS_PORT:-8765}}"
readonly TIMEOUT="${3:-${HC_TIMEOUT:-5}}"
readonly SCRIPT_NAME="$(basename "$0")"

# ---------------------------------------------------------------------------
# Logging Helpers
# ---------------------------------------------------------------------------
log_info()  { echo "[INFO]  ${SCRIPT_NAME}: $*"; }
log_warn()  { echo "[WARN]  ${SCRIPT_NAME}: $*" >&2; }
log_error() { echo "[ERROR] ${SCRIPT_NAME}: $*" >&2; }

# ---------------------------------------------------------------------------
# Pre-flight: ensure we have a tool for TCP probing
# ---------------------------------------------------------------------------
TCP_TOOL=""

if command -v nc &>/dev/null; then
    TCP_TOOL="nc"
elif command -v ncat &>/dev/null; then
    TCP_TOOL="ncat"
elif command -v bash &>/dev/null && [[ -e /dev/tcp ]]; then
    TCP_TOOL="bash_builtin"
elif command -v python3 &>/dev/null; then
    TCP_TOOL="python3"
else
    log_error "Tidak ditemukan tool TCP probe (nc, ncat, /dev/tcp, atau python3)."
    exit 1
fi

log_info "Menggunakan tool: ${TCP_TOOL} | Target: ${HOST}:${PORT} | Timeout: ${TIMEOUT}s"

# ---------------------------------------------------------------------------
# Step 1: TCP Port Connectivity Check
# ---------------------------------------------------------------------------
tcp_check() {
    case "${TCP_TOOL}" in
        nc)
            nc -z -w "${TIMEOUT}" "${HOST}" "${PORT}" 2>/dev/null
            ;;
        ncat)
            ncat -z -w "${TIMEOUT}" "${HOST}" "${PORT}" 2>/dev/null
            ;;
        bash_builtin)
            timeout "${TIMEOUT}" bash -c "echo >/dev/tcp/${HOST}/${PORT}" 2>/dev/null
            ;;
        python3)
            python3 -c "
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.settimeout(${TIMEOUT})
try:
    s.connect(('${HOST}', ${PORT}))
    s.close()
    sys.exit(0)
except Exception:
    sys.exit(1)
"
            ;;
    esac
}

log_info "Step 1/2 — Memeriksa konektivitas TCP ke ${HOST}:${PORT}…"

if ! tcp_check; then
    log_error "GAGAL — Port ${PORT} tidak dapat dijangkau pada ${HOST} (timeout ${TIMEOUT}s)."
    exit 1
fi

log_info "Step 1/2 — OK, port ${PORT} terbuka."

# ---------------------------------------------------------------------------
# Step 2: WebSocket Handshake Verification
# ---------------------------------------------------------------------------
log_info "Step 2/2 — Memverifikasi WebSocket handshake…"

ws_handshake_check() {
    # Kirim HTTP Upgrade request dan periksa response "101 Switching Protocols"
    if command -v python3 &>/dev/null; then
        python3 -c "
import socket, sys, ssl

HOST = '${HOST}'
PORT = ${PORT}
TIMEOUT = ${TIMEOUT}

try:
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.settimeout(TIMEOUT)
    s.connect((HOST, PORT))

    # Kirim WebSocket upgrade request (RFC 6455)
    upgrade_request = (
        'GET / HTTP/1.1\r\n'
        'Host: {}:{}\r\n'
        'Upgrade: websocket\r\n'
        'Connection: Upgrade\r\n'
        'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n'
        'Sec-WebSocket-Version: 13\r\n'
        '\r\n'
    ).format(HOST, PORT)

    s.sendall(upgrade_request.encode('utf-8'))

    # Baca response
    response = b''
    while b'\r\n\r\n' not in response:
        chunk = s.recv(4096)
        if not chunk:
            break
        response += chunk

    s.close()

    response_str = response.decode('utf-8', errors='replace')

    if '101' in response_str and 'Switching Protocols' in response_str:
        print('[INFO]  healthcheck.sh: WebSocket handshake berhasil (101 Switching Protocols)')
        sys.exit(0)
    else:
        print('[ERROR] healthcheck.sh: Response bukan 101 Switching Protocols', file=sys.stderr)
        print('[DEBUG] Response: ' + response_str[:200], file=sys.stderr)
        sys.exit(1)

except socket.timeout:
    print('[ERROR] healthcheck.sh: Timeout saat WebSocket handshake ({} s)'.format(TIMEOUT), file=sys.stderr)
    sys.exit(1)
except ConnectionRefusedError:
    print('[ERROR] healthcheck.sh: Koneksi ditolak oleh {}:{}'.format(HOST, PORT), file=sys.stderr)
    sys.exit(1)
except Exception as e:
    print('[ERROR] healthcheck.sh: Gagal handshake — {}'.format(e), file=sys.stderr)
    sys.exit(1)
"
    else
        # Fallback: TCP sudah OK di step 1, anggap healthy
        log_warn "python3 tidak tersedia — melewatkan verifikasi handshake WebSocket."
        return 0
    fi
}

if ws_handshake_check; then
    log_info "HEALTHY — Layanan Track Publisher berjalan normal di ${HOST}:${PORT}."
    exit 0
else
    log_error "UNHEALTHY — WebSocket handshake gagal di ${HOST}:${PORT}."
    exit 1
fi
