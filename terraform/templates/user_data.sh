#!/bin/bash
# =============================================================================
# EC2 User Data — Bootstrap Docker & Run Track Publisher Container
# =============================================================================
set -euxo pipefail

# --- System Update ---
dnf update -y

# --- Install Docker ---
dnf install -y docker
systemctl enable docker
systemctl start docker

# --- Login ke ECR ---
aws ecr get-login-password --region ${aws_region} | \
    docker login --username AWS --password-stdin ${ecr_repo_url}

# --- Pull & Run Container ---
docker pull ${ecr_repo_url}:${image_tag}

docker run -d \
    --name track-publisher \
    --restart unless-stopped \
    --read-only \
    --tmpfs /tmp:rw,noexec,nosuid,size=64m \
    --cap-drop ALL \
    --security-opt no-new-privileges:true \
    --pids-limit 100 \
    --memory 256m \
    --memory-swap 256m \
    --cpus 0.5 \
    -e WS_HOST=0.0.0.0 \
    -e WS_PORT=${ws_port} \
    -e LOG_LEVEL=INFO \
    -p ${ws_port}:${ws_port} \
    ${ecr_repo_url}:${image_tag}

echo "Track Publisher deployed successfully!"
