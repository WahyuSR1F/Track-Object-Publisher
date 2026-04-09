# Track Object Publisher — DevOps Infrastructure

Service backend berbasis WebSocket yang nge-stream koordinat track object (kawan/lawan) ke semua subscriber secara real-time. Repo ini isinya bukan cuma app-nya, tapi juga full stack infra: Docker, Terraform, CI/CD pipeline, sampe health check script.

Ini Proof of Concept, jadi app-nya dummy — tapi infra-nya serius. Treat this as production-ready foundation.

---

## Apa Isi Repo Ini

```
.
├── app/
│   ├── app.py                 # websocket publisher, python asyncio
│   └── requirements.txt
├── scripts/
│   ├── healthcheck.sh         # socket health check (TCP + WS handshake)
│   └── docker-run.sh          # referensi docker run flags yang hardened
├── terraform/
│   ├── main.tf                # VPC, EC2, SG, IAM, ECR — semua di sini
│   ├── variables.tf
│   ├── outputs.tf
│   ├── terraform.tfvars       # env: simulation
│   └── templates/
│       └── user_data.sh       # bootstrap script buat EC2
├── .github/workflows/
│   └── deploy.yml             # CI/CD pipeline (GitHub Actions)
├── Dockerfile                 # multi-stage, hardened
├── docker-compose.yml         # buat local dev
├── .dockerignore
└── .gitignore
```

---

## Soal App-nya

Publisher sederhana pake `websockets` library (Python). Dia generate 5 track object — 3 friendly, 2 hostile — terus broadcast koordinatnya tiap detik ke semua client yang connect.

Data yang di-stream formatnya JSON:

```json
{
  "tracks": [
    {
      "id": "TRK-001",
      "type": "FRIENDLY",
      "callsign": "ALPHA-1",
      "latitude": -6.2088,
      "longitude": 106.8456,
      "altitude_ft": 35000,
      "heading_deg": 270.5,
      "speed_knots": 450,
      "timestamp": "2026-04-09T12:00:00+00:00"
    }
  ]
}
```

Koordinat-nya di-randomize dikit tiap cycle biar keliatan gerak. Bukan simulator beneran, tapi cukup buat ngetes infra pipeline end-to-end.

Config lewat env vars:

| Env Var | Default | Keterangan |
|---------|---------|------------|
| `WS_HOST` | `0.0.0.0` | Bind address |
| `WS_PORT` | `8765` | Port WebSocket |
| `PUBLISH_INTERVAL` | `1.0` | Interval broadcast (detik) |
| `LOG_LEVEL` | `INFO` | `DEBUG`, `INFO`, `WARNING`, `ERROR` |

---

## 1. Containerization

### Kenapa Dockerfile-nya Ribet?

Karena konteksnya military-grade. Bukan sekadar `FROM python → COPY → CMD` terus kelar.

Yang diterapin:

- **Multi-stage build** (3 stage). Stage pertama install deps, stage kedua hardening OS, stage ketiga cuma runtime. Build tools ga ikut ke image final — jadi attack surface kecil.
- **Non-root user**. App jalan sebagai `appuser` (UID 10001). Kalau somehow ada RCE, attacker ga dapet root.
- **SUID/SGID bit di-strip semua**. Ga ada binary yang bisa privilege escalation lewat setuid.
- **Shell di-disable**. User selain root shell-nya di-point ke `/usr/sbin/nologin`. Attacker gabisa spawn shell.
- **Read-only filesystem**. Di Dockerfile permission 555, di runtime mount `--read-only`. Attacker gabisa nulis file.
- **No pip cache**. `--no-cache-dir` biar image bersih dan kecil.

Runtime-nya juga di-lock:
```bash
docker run \
    --read-only \
    --cap-drop ALL \
    --security-opt no-new-privileges:true \
    --pids-limit 100 \
    --memory 256m \
    --cpus 0.5 \
    ...
```

`cap-drop ALL` itu artinya container ga punya Linux capability sama sekali. Ga bisa `chown`, ga bisa bind privileged port, ga bisa apa-apa selain jalanin app. Dikombinasi `no-new-privileges`, child process juga gabisa escalate.

### Build & Run Lokal

```bash
# pake compose, paling gampang
docker compose up --build -d
docker compose logs -f

# atau manual
docker build -t track-publisher .
docker run -d -p 8765:8765 --name tp track-publisher
```

### Test Connect

```bash
# install dulu kalau belum
pip install websockets

python3 -c "
import asyncio, websockets, json
async def test():
    async with websockets.connect('ws://localhost:8765') as ws:
        msg = json.loads(await ws.recv())
        print(json.dumps(msg, indent=2))
asyncio.run(test())
"
```

Kalau keluar JSON track data, berarti jalan.

---

## 2. Infrastructure as Code (Terraform)

Terraform-nya provisioning di AWS, pake resource yang Free Tier eligible:

- **VPC** — biar ga nebeng default VPC. Ada subnet, internet gateway, route table sendiri.
- **EC2 t2.micro** — Amazon Linux 2023. Cukup buat PoC.
- **Security Group** — ini yang penting. Cuma buka port yang perlu:
  - Ingress: `22` (SSH, dari IP admin aja), `8765` (WebSocket)
  - Egress: `443` (HTTPS buat pull image), `80` (package repo), `53/udp` (DNS)
  - Sisanya? **Implicit deny.** Ga ada port lain yang terbuka.
- **IAM Role** — least privilege. EC2 cuma boleh pull dari ECR sama nulis ke CloudWatch. Ga lebih.
- **ECR** — container registry. Image immutable (tag gabisa di-overwrite), auto-scan tiap push, encrypted at rest.

EC2-nya juga di-hardening:
- **IMDSv2 wajib** — ini buat nge-block SSRF attack yang coba hit metadata endpoint (169.254.169.254). Banyak breach gara-gara ini, jadi kita enforce v2 yang pake token.
- **EBS encrypted** — volume disk dienkripsi.

### Cara Pake

```bash
cd terraform/

# init provider
terraform init

# liat dulu mau ngapain
terraform plan -var-file="terraform.tfvars"

# apply
terraform apply -var-file="terraform.tfvars"

# selesai, liat output
terraform output
# → instance_public_ip = "x.x.x.x"
# → websocket_endpoint = "ws://x.x.x.x:8765"
```

> **Catatan**: `allowed_ssh_cidrs` dan `allowed_ws_cidrs` defaultnya `0.0.0.0/0`. Ini buat dev aja. Di production **harus** diganti IP spesifik. Jangan lupa.

---

## 3. Health Check

File: `scripts/healthcheck.sh`

Bukan sekadar `curl http://localhost/health`. Ini service WebSocket, jadi health check-nya harus verifikasi di level socket.

**2 tahap:**

1. **TCP check** — port-nya kebuka ga? Pake `nc -z` (atau `ncat`, atau `/dev/tcp`, atau fallback ke `python3` — script auto-detect mana yang available).
2. **WebSocket handshake** — kirim HTTP Upgrade request sesuai RFC 6455, terus cek response-nya `101 Switching Protocols`. Kalau bukan 101, berarti service-nya ada tapi ga bener.

Exit code:
- `0` → healthy, port terbuka dan handshake sukses
- `1` → unhealthy, entah port mati, timeout, atau handshake gagal

```bash
# default: 127.0.0.1:8765, timeout 5s
./healthcheck.sh

# custom
./healthcheck.sh 10.0.1.50 8765 10

# atau lewat env var
WS_HOST=10.0.1.50 WS_PORT=8765 HC_TIMEOUT=3 ./healthcheck.sh
```

Script ini juga dipake di Dockerfile `HEALTHCHECK` dan di CI/CD pipeline. Satu script, dipake di mana-mana.

---

## 4. CI/CD Pipeline

File: `.github/workflows/deploy.yml`

Pipeline ini trigger di push ke `main`/`develop` dan tag `v*`. Ada 5 job, sequential dimana perlu:

```
Build Image ──┬──→ Security Scan (Trivy) ──┬──→ Push to ECR ──→ Deploy
              └──→ Health Check ────────────┘
```

### Job breakdown:

**Build** — Build Docker image pake Buildx, cache di GitHub Actions cache. Image di-save jadi artifact biar bisa dipake job lain.

**Security Scan** — Trivy jalanin 4 scan:
- Vulnerability scan (CRITICAL + HIGH → gagalin pipeline)
- SARIF output (muncul di GitHub Security tab)
- Config scan (cek Dockerfile best practices)
- Secret scan (ada hardcoded credential? → gagalin pipeline)

Ini bukan basa-basi. Kalau ada CVE severity HIGH di dependency, pipeline stop. Ga ada image yang push ke registry kalau ga lolos scan.

**Health Check** — Start container di runner, tunggu startup, jalanin `healthcheck.sh`, terus verifikasi data streaming beneran jalan. Bukan cuma "containernya nyala" tapi "datanya beneran keluar dan formatnya bener".

**Push to ECR** — Login pake OIDC (ga ada AWS key yang hardcoded di secrets, way more secure). Tag pake SHA commit + `latest`. Cuma jalan di `main` branch sama version tags.

**Deploy** — SSH ke EC2, pull image baru, stop container lama, start yang baru. Container di-run pake hardened flags yang sama kayak di local. Pake GitHub Environment `simulation` buat approval gate kalau perlu.

### Secrets yang perlu di-set di GitHub:

| Secret | Isi |
|--------|-----|
| `AWS_ROLE_ARN` | ARN dari IAM Role buat OIDC auth |
| `DEPLOY_HOST` | IP publik EC2 |
| `DEPLOY_SSH_KEY` | Private key SSH |
| `ECR_REGISTRY` | URL ECR (misal `123456789.dkr.ecr.ap-southeast-1.amazonaws.com`) |

---

## Security Summary

Kalau ditanya "keamanannya gimana", ini ringkasannya per layer:

| Layer | Yang Diterapkan |
|-------|----------------|
| **Supply chain** | Trivy scan, ECR scan on push, image tag immutability, `.dockerignore` |
| **Image** | Multi-stage build, non-root, SUID removed, minimal base |
| **Runtime** | Read-only FS, `cap-drop ALL`, `no-new-privileges`, resource limits |
| **Network** | Security Group strict, hanya port 22 & 8765, egress filtered |
| **Infra** | IMDSv2 enforced, encrypted EBS, IAM least-privilege |
| **CI/CD** | OIDC auth (no hardcoded creds), secret scanning, SARIF reporting |

Defense in depth. Kalau satu layer jebol, masih ada layer lain.

---

## Notes

- Ini PoC. App-nya dummy, datanya random. Tapi pipeline dan infra-nya production-quality.
- Terraform state defaultnya local. Buat tim, pake S3 backend + DynamoDB lock (confignya udah ada di `main.tf`, tinggal uncomment).
- WebSocket-nya belum TLS. Buat production, tambahin reverse proxy (Nginx/Caddy) atau terminate TLS di load balancer.
- Monitoring belum di-setup. Next step: CloudWatch Alarms atau Prometheus + Grafana.

---

*Last updated: April 2026*
