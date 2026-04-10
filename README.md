<p align="center">
  <h1 align="center">🛰️ Track Object Publisher</h1>
  <p align="center">
    <strong>Real-Time Tactical Object Streaming via WebSocket</strong>
  </p>
  <p align="center">
    Secure · Containerized · Infrastructure-Ready · Fully Automated
  </p>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Python-3.12-blue?logo=python&logoColor=white" alt="Python">
  <img src="https://img.shields.io/badge/Docker-Multi--Stage-2496ED?logo=docker&logoColor=white" alt="Docker">
  <img src="https://img.shields.io/badge/Terraform-AWS-844FBA?logo=terraform&logoColor=white" alt="Terraform">
  <img src="https://img.shields.io/badge/CI%2FCD-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white" alt="CI/CD">
  <img src="https://img.shields.io/badge/Security-Military%20Grade-critical?logo=shield&logoColor=white" alt="Security">
</p>

---

## Overview

**Track Object Publisher** adalah layanan backend berbasis WebSocket yang dirancang untuk memancarkan koordinat *Track Object* (Kawan/Lawan) secara real-time kepada seluruh subscriber yang terhubung. Layanan ini dibangun dengan pendekatan **security-first** dan dilengkapi infrastruktur DevOps end-to-end yang siap digunakan pada environment simulasi maupun production.

Repository ini mencakup empat pilar utama:

| Pilar | Deskripsi |
|-------|-----------|
| 🐳 **Containerization** | Dockerfile multi-stage dengan praktik keamanan tingkat lanjut (Military Grade) |
| 🏗️ **Infrastructure as Code** | Terraform configuration untuk provisioning AWS (VPC, EC2, Security Group, ECR) |
| 🏥 **Health Check** | Script verifikasi koneksi socket dengan two-phase checking (TCP + WebSocket Handshake) |
| ⚙️ **CI/CD Pipeline** | GitHub Actions pipeline: Build → Security Scan → Health Check → Push → Deploy |

---

## Architecture

```
                    ┌─────────────────────────────────────────────────┐
                    │              AWS Cloud (ap-southeast-1)         │
                    │                                                 │
                    │   ┌─────────────────────────────────────────┐   │
                    │   │           VPC (10.0.0.0/16)             │   │
                    │   │                                         │   │
                    │   │   ┌─────────────────────────────────┐   │   │
                    │   │   │    Public Subnet (10.0.1.0/24)  │   │   │
                    │   │   │                                 │   │   │
  Subscribers ─────────────────▶  EC2 (t2.micro)             │   │   │
    :8765 (WS)      │   │   │    ├── Docker Container        │   │   │
                    │   │   │    │   └── Track Publisher      │   │   │
  Admin ────────────────────────▶│       (non-root, r/o fs)   │   │   │
    :22 (SSH)       │   │   │    └── CloudWatch Agent         │   │   │
                    │   │   └─────────────────────────────────┘   │   │
                    │   │                                         │   │
                    │   │          Security Group                 │   │
                    │   │     IN:  22 (SSH), 8765 (WS)           │   │
                    │   │     OUT: 443, 80, 53/udp               │   │
                    │   └─────────────────────────────────────────┘   │
                    │                                                 │
                    │   ┌──────────────┐    ┌──────────────────────┐  │
                    │   │  ECR         │    │  IAM Role            │  │
                    │   │  (Registry)  │    │  (Least Privilege)   │  │
                    │   └──────────────┘    └──────────────────────┘  │
                    └─────────────────────────────────────────────────┘
```

---

## Data Format

Setiap cycle, layanan memancarkan data track object dalam format JSON berikut:

```json
{
  "tracks": [
    {
      "id": "TRK-001",
      "type": "FRIENDLY",
      "callsign": "ALPHA-1",
      "latitude": -6.208800,
      "longitude": 106.845600,
      "altitude_ft": 35000,
      "heading_deg": 270.5,
      "speed_knots": 450,
      "timestamp": "2026-04-09T12:00:00+00:00"
    }
  ]
}
```

Secara default, layanan memancarkan **5 track object** (3 Friendly, 2 Hostile) dengan koordinat yang diperbarui setiap 1 detik.

---

## Project Structure

```
devops-len/
│
├── app/
│   ├── app.py                          # Application source code
│   └── requirements.txt               # Python dependencies
│
├── scripts/
│   ├── healthcheck.sh                  # Two-phase socket health check
│   └── docker-run.sh                   # Hardened docker run reference
│
├── terraform/
│   ├── main.tf                         # Core infrastructure definition
│   ├── variables.tf                    # Input variable declarations
│   ├── outputs.tf                      # Output value declarations
│   ├── terraform.tfvars                # Environment-specific values
│   └── templates/
│       └── user_data.sh                # EC2 instance bootstrap
│
├── .github/workflows/
│   └── deploy.yml                      # CI/CD pipeline definition
│
├── Dockerfile                          # Multi-stage container build
├── docker-compose.yml                  # Local development environment
├── .dockerignore                       # Build context exclusion rules
└── .gitignore
```

---

## 1 · Containerization

### Military-Grade Security Implementation

Dockerfile menggunakan arsitektur **multi-stage build** dengan tiga tahap terisolasi untuk meminimalkan attack surface pada image final.

```
┌──────────────┐      ┌──────────────┐      ┌──────────────┐
│   BUILDER    │      │   HARDENED   │      │   RUNTIME    │
│              │      │              │      │              │
│ Install deps │─────▶│ OS patching  │─────▶│ Copy app     │
│ ke venv      │      │ SUID removal │      │ Set perms    │
│              │      │ Shell disable│      │ Non-root usr │
│              │      │ Create user  │      │ HEALTHCHECK  │
└──────────────┘      └──────────────┘      └──────────────┘
  (discarded)           (inherited)           (final image)
```

#### Checklist Keamanan

| Kategori | Kontrol | Keterangan |
|----------|---------|------------|
| **Image** | Multi-stage build | Build tools tidak masuk ke image final |
| **Image** | OS patches applied | `apt-get upgrade` pada build time |
| **Image** | Minimal footprint | Cache, docs, man pages dihapus |
| **Access** | Non-root execution | UID 10001, GID 10001 |
| **Access** | Shell disabled | `/usr/sbin/nologin` untuk seluruh user |
| **Access** | SUID/SGID removed | Privilege escalation via binary dicegah |
| **Filesystem** | Read-only permissions | Application files di-set 555 |
| **Filesystem** | COPY --chown | File ownership langsung non-root |
| **Supply Chain** | .dockerignore | Secrets dan infra code tidak masuk build context |
| **Observability** | HEALTHCHECK directive | Docker daemon auto-detect service failure |
| **Traceability** | OCI-standard labels | Image metadata untuk audit trail |

#### Runtime Hardening

Saat container dijalankan, diterapkan kontrol keamanan tambahan di level runtime:

```
--read-only                              Filesystem tidak dapat ditulis
--tmpfs /tmp:rw,noexec,nosuid,size=64m   Temporary storage tanpa execute permission
--cap-drop ALL                           Seluruh Linux capabilities dicabut
--security-opt no-new-privileges:true    Privilege escalation pada child process dicegah
--pids-limit 100                         Proteksi terhadap fork bomb
--memory 256m --memory-swap 256m         Batas resource memory (tanpa swap overflow)
--cpus 0.5                               Batas resource CPU
```

---

## 2 · Infrastructure as Code

### AWS Resource Provisioning

Terraform configuration mem-provisioning infrastruktur berikut pada AWS region `ap-southeast-1` (Singapore):

| Resource | Spesifikasi | Keterangan |
|----------|-------------|------------|
| **VPC** | `10.0.0.0/16` | Isolated network, DNS enabled |
| **Subnet** | `10.0.1.0/24` (public) | Single AZ untuk PoC |
| **Internet Gateway** | Attached ke VPC | Akses internet outbound |
| **EC2 Instance** | `t2.micro` | Free Tier eligible, Amazon Linux 2023 |
| **Security Group** | Strict ingress/egress | Hanya port yang diperlukan |
| **IAM Role** | Least-privilege | ECR pull + CloudWatch logs saja |
| **ECR Repository** | Immutable tags | Auto-scan, encrypted, lifecycle policy |

### Security Group Rules

Hanya port yang diperlukan yang dibuka. Seluruh traffic lainnya di-deny secara implisit.

| Direction | Port | Protocol | Source | Fungsi |
|-----------|------|----------|--------|--------|
| Ingress | 22 | TCP | Admin CIDRs | Remote management (SSH) |
| Ingress | 8765 | TCP | Subscriber CIDRs | WebSocket data stream |
| Egress | 443 | TCP | `0.0.0.0/0` | Image pull, OS updates |
| Egress | 80 | TCP | `0.0.0.0/0` | Package repositories |
| Egress | 53 | UDP | `0.0.0.0/0` | DNS resolution |

### Instance-Level Security

- **IMDSv2 Enforced** — Instance Metadata Service v2 (token-based) diwajibkan untuk mencegah serangan SSRF
- **Encrypted EBS Volume** — Root volume dienkripsi menggunakan AES-256
- **Automated Bootstrap** — User data script menginstall Docker dan menjalankan container dengan hardened flags

### Penggunaan

```bash
cd terraform/

terraform init
terraform plan -var-file="terraform.tfvars"
terraform apply -var-file="terraform.tfvars"

# Output: instance IP, WebSocket endpoint, ECR URL
terraform output
```

> ⚠️ Variable `allowed_ssh_cidrs` dan `allowed_ws_cidrs` harus diubah dari `0.0.0.0/0` ke IP spesifik sebelum deployment ke environment production.

---

## 3 · Health Check Script

### Two-Phase Socket Verification

Health check dirancang khusus untuk layanan berbasis socket, dengan dua tahap verifikasi:

```
Phase 1: TCP Connectivity          Phase 2: WebSocket Handshake
┌─────────────────────────┐        ┌─────────────────────────────────┐
│                         │        │                                 │
│  nc / ncat / python3    │───OK──▶│  HTTP Upgrade Request (RFC 6455)│
│  connect ke HOST:PORT   │        │  → Expect: 101 Switching Proto  │
│                         │        │                                 │
└────────────┬────────────┘        └──────────────┬──────────────────┘
             │                                    │
         FAIL → exit 1                        FAIL → exit 1
                                              OK   → exit 0
```

| Fitur | Detail |
|-------|--------|
| Multi-tool support | Otomatis mendeteksi `nc`, `ncat`, `/dev/tcp`, atau `python3` |
| Configurable timeout | Default 5 detik, dapat disesuaikan via parameter atau environment variable |
| RFC 6455 compliance | Handshake verification sesuai standar WebSocket protocol |
| Exit code standard | `0` (healthy) / `1` (unhealthy) — kompatibel dengan Docker HEALTHCHECK |
| Reusable | Digunakan secara konsisten di Dockerfile, Docker Compose, dan CI/CD pipeline |

### Penggunaan

```bash
# Default configuration
./scripts/healthcheck.sh

# Custom target
./scripts/healthcheck.sh 192.168.1.100 8765 10

# Via environment variables
WS_HOST=10.0.1.50 WS_PORT=8765 HC_TIMEOUT=3 ./scripts/healthcheck.sh
```

---

## 4 · CI/CD Pipeline

### Pipeline Overview

GitHub Actions workflow yang merangkai seluruh proses dari build hingga deployment:

```
 Push / PR                                                          Simulation
 (main, develop, v*)                                                Environment
       │                                                                 │
       ▼                                                                 ▼
 ┌───────────┐     ┌────────────────┐     ┌───────────┐     ┌───────────────────┐
 │   BUILD   │────▶│ SECURITY SCAN  │────▶│  PUSH TO  │────▶│     DEPLOY TO     │
 │   Image   │  │  │    (Trivy)     │  │  │    ECR    │     │    SIMULATION     │
 └───────────┘  │  └────────────────┘  │  └───────────┘     └───────────────────┘
                │  ┌────────────────┐  │
                └─▶│ HEALTH CHECK   │──┘
                   │ Verification   │
                   └────────────────┘
```

### Job Detail

| Job | Fungsi | Trigger |
|-----|--------|---------|
| **Build** | Build Docker image via Buildx, caching enabled, simpan sebagai artifact | Semua push & PR |
| **Security Scan** | Trivy: vulnerability scan, config scan, secret scan, SARIF report | Semua push & PR |
| **Health Check** | Start container, jalankan healthcheck.sh, verifikasi data streaming | Semua push & PR |
| **Push to ECR** | Tag image (SHA + latest), push ke Amazon ECR | `main` branch & `v*` tags |
| **Deploy** | SSH ke EC2, pull image baru, run container dengan hardened flags | `main` branch only |

### Security Scanning Detail

Pipeline menjalankan empat jenis scan untuk memastikan image aman sebelum di-push:

| Scan | Severity | Aksi jika ditemukan |
|------|----------|---------------------|
| Vulnerability scan | CRITICAL, HIGH | ❌ Pipeline gagal |
| Secret scan | Semua | ❌ Pipeline gagal |
| Config scan | CRITICAL, HIGH, MEDIUM | ⚠️ Warning (tidak gagal) |
| SARIF report | Semua | 📊 Upload ke GitHub Security tab |

### Pipeline Security Controls

- **OIDC Authentication** — Tidak ada AWS credentials yang disimpan sebagai hardcoded secret
- **Least-privilege permissions** — Workflow hanya meminta `contents: read` dan `security-events: write`
- **Concurrency control** — Maksimal 1 deployment per branch, in-progress dibatalkan otomatis
- **Environment gates** — Job deploy menggunakan GitHub Environment untuk approval workflow

### Required Secrets

| Secret | Keterangan |
|--------|------------|
| `AWS_ROLE_ARN` | IAM Role ARN untuk OIDC authentication |
| `DEPLOY_HOST` | Public IP atau hostname target EC2 instance |
| `DEPLOY_SSH_KEY` | Private SSH key untuk remote deployment |
| `ECR_REGISTRY` | ECR registry URL |

---

## Quick Start

### Prasyarat

- Docker Engine ≥ 20.10
- Docker Compose ≥ 2.0
- Python ≥ 3.10 (untuk testing)

### Menjalankan Secara Lokal

```bash
# Clone repository
git clone <repository-url>
cd devops-len

# Build dan jalankan
docker compose up --build -d

# Verifikasi layanan berjalan
docker compose ps
docker compose logs -f track-publisher

# Test koneksi WebSocket
pip install websockets
python3 -c "
import asyncio, websockets, json
async def test():
    async with websockets.connect('ws://localhost:8765') as ws:
        data = json.loads(await ws.recv())
        print(json.dumps(data, indent=2))
asyncio.run(test())
"

# Jalankan health check
bash scripts/healthcheck.sh 127.0.0.1 8765 5

# Hentikan layanan
docker compose down
```

---

## Configuration

| Environment Variable | Default | Deskripsi |
|----------------------|---------|-----------|
| `WS_HOST` | `0.0.0.0` | Bind address WebSocket server |
| `WS_PORT` | `8765` | Port WebSocket server |
| `PUBLISH_INTERVAL` | `1.0` | Interval broadcast dalam detik |
| `LOG_LEVEL` | `INFO` | Level logging (`DEBUG`, `INFO`, `WARNING`, `ERROR`) |

---

## Security at Every Layer

```
┌─────────────────────────────────────────────────────────┐
│  LAYER 5: CI/CD PIPELINE                                │
│  OIDC auth · Secret scan · Vulnerability scan · SARIF   │
├─────────────────────────────────────────────────────────┤
│  LAYER 4: ACCESS CONTROL                                │
│  IAM least-privilege · SSH key auth · OIDC federation   │
├─────────────────────────────────────────────────────────┤
│  LAYER 3: NETWORK                                       │
│  Security Group (strict) · VPC isolation · IMDSv2       │
├─────────────────────────────────────────────────────────┤
│  LAYER 2: CONTAINER RUNTIME                             │
│  Read-only FS · CAP_DROP ALL · no-new-privileges        │
│  Resource limits (CPU/Memory/PIDs)                      │
├─────────────────────────────────────────────────────────┤
│  LAYER 1: CONTAINER IMAGE                               │
│  Multi-stage build · Non-root · SUID removed            │
│  Minimal base · Encrypted registry · Immutable tags     │
└─────────────────────────────────────────────────────────┘
```

---

## Roadmap

- [ ] TLS termination untuk WebSocket (WSS)
- [ ] Monitoring & alerting (CloudWatch Alarms / Prometheus + Grafana)
- [ ] Terraform remote backend (S3 + DynamoDB state locking)
- [ ] Horizontal scaling dengan ECS Fargate atau EKS
- [ ] Integration testing suite dalam pipeline

---

<p align="center">
  <sub>Built for simulation environments · Production-grade infrastructure · April 2026</sub>
</p>
