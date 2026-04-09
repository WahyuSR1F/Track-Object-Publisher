# =============================================================================
# Terraform Variables — Simulation Environment
# =============================================================================

aws_region         = "ap-southeast-1"
environment        = "simulation"
project_name       = "track-publisher"
instance_type      = "t2.micro"
ws_port            = 8765
ssh_key_name       = "track-publisher-key"
image_tag          = "latest"

# ⚠️  SECURITY: Ganti dengan IP admin yang spesifik di production!
allowed_ssh_cidrs = ["0.0.0.0/0"]
allowed_ws_cidrs  = ["0.0.0.0/0"]
