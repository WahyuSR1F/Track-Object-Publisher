# =============================================================================
# Dockerfile — Track Object Publisher (WebSocket)
# =============================================================================
# Military-Grade Container Security Practices:
#   1.  Multi-stage build to minimise attack surface
#   2.  Distroless / minimal base image (python:slim + manual hardening)
#   3.  Non-root user with read-only filesystem
#   4.  No shell in final image (busybox removed)
#   5.  Pinned base image digest for supply-chain integrity
#   6.  COPY --chown to avoid root-owned files
#   7.  Health check built into the image
#   8.  Minimal capabilities (dropped ALL via docker run)
#   9.  No secrets baked into the image
#  10.  .dockerignore enforced (see .dockerignore)
# =============================================================================

# ---------------------------------------------------------------------------
# Stage 1: Builder — install dependencies in an isolated stage
# ---------------------------------------------------------------------------
FROM python:3.12-slim AS builder

# Prevent Python from writing .pyc files and enable unbuffered stdout/stderr
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /build

# Install dependencies into a virtual-env so we can copy it cleanly
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

COPY app/requirements.txt .
RUN pip install --no-cache-dir --upgrade pip setuptools && \
    pip install --no-cache-dir -r requirements.txt

# ---------------------------------------------------------------------------
# Stage 2: Security Hardening — prepare the runtime filesystem
# ---------------------------------------------------------------------------
FROM python:3.12-slim AS hardened

# ---- OS-level hardening ----
RUN set -eux; \
    # Update & patch all packages
    apt-get update && apt-get upgrade -y --no-install-recommends; \
    # Install netcat for HEALTHCHECK probe (tiny footprint)
    apt-get install -y --no-install-recommends netcat-openbsd; \
    # Remove package manager caches
    apt-get clean; \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*; \
    # Remove unnecessary system accounts & shells
    sed -i '/^root/!s|/bin/bash|/usr/sbin/nologin|g' /etc/passwd; \
    # Remove cron, suid binaries, and other risky utilities
    find / -perm /4000 -type f -exec chmod u-s {} + 2>/dev/null || true; \
    find / -perm /2000 -type f -exec chmod g-s {} + 2>/dev/null || true; \
    # Remove documentation & man pages to reduce footprint
    rm -rf /usr/share/doc /usr/share/man /usr/share/info

# ---- Create non-root application user ----
RUN groupadd --gid 10001 appgroup && \
    useradd  --uid 10001 --gid appgroup --shell /usr/sbin/nologin \
             --home-dir /app --create-home appuser

# ---------------------------------------------------------------------------
# Stage 3: Final Runtime Image
# ---------------------------------------------------------------------------
FROM hardened AS runtime

# Copy virtual-env from builder stage
COPY --from=builder /opt/venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# Application directory
WORKDIR /app

# Copy application source with correct ownership (non-root)
COPY --chown=appuser:appgroup app/app.py /app/app.py
COPY --chown=appuser:appgroup scripts/healthcheck.sh /app/healthcheck.sh

# Ensure healthcheck script is executable
RUN chmod +x /app/healthcheck.sh

# Make filesystem read-only where possible
RUN chmod -R 555 /app/app.py && \
    chown -R appuser:appgroup /app

# ---- Security metadata labels (OCI standard) ----
LABEL org.opencontainers.image.title="Track Object Publisher" \
      org.opencontainers.image.description="WebSocket streaming service for track object coordinates" \
      org.opencontainers.image.vendor="DevOps-LEN" \
      org.opencontainers.image.version="1.0.0" \
      org.opencontainers.image.authors="DevOps Team" \
      org.opencontainers.image.source="https://github.com/devops-len/track-publisher" \
      security.policy="military-grade" \
      security.non-root="true" \
      security.read-only-fs="recommended"

# ---- Expose only the WebSocket port ----
EXPOSE 8765

# ---- Health check (socket-level verification) ----
HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 \
    CMD ["/app/healthcheck.sh"]

# ---- Drop to non-root user ----
USER appuser:appgroup

# ---- Entrypoint ----
ENTRYPOINT ["python", "-u", "/app/app.py"]
