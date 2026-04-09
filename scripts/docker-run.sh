# docker-run.sh — Hardened Container Runtime Flags
# Gunakan perintah ini untuk menjalankan container dengan keamanan military-grade

docker run -d \
    --name track-publisher \
    --restart unless-stopped \
    \
    # === Filesystem Security ===
    --read-only \
    --tmpfs /tmp:rw,noexec,nosuid,size=64m \
    \
    # === Capability Restrictions ===
    --cap-drop ALL \
    --security-opt no-new-privileges:true \
    --security-opt apparmor=docker-default \
    \
    # === Resource Limits (DoS Prevention) ===
    --pids-limit 100 \
    --memory 256m \
    --memory-swap 256m \
    --cpus 0.5 \
    --ulimit nofile=1024:2048 \
    \
    # === Network ===
    -p 8765:8765 \
    \
    # === Environment ===
    -e WS_HOST=0.0.0.0 \
    -e WS_PORT=8765 \
    -e LOG_LEVEL=INFO \
    \
    # === Logging ===
    --log-driver json-file \
    --log-opt max-size=10m \
    --log-opt max-file=3 \
    \
    track-publisher:latest
