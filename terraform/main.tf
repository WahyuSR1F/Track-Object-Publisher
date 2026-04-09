# =============================================================================
# Terraform — Main Configuration
# Track Object Publisher Infrastructure (AWS)
# =============================================================================
# Provisioning:
#   - VPC with public subnet
#   - EC2 instance (t2.micro — Free Tier eligible)
#   - Security Group dengan aturan ketat (hanya port yang diperlukan)
#   - IAM Role untuk ECR & CloudWatch access
# =============================================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Backend configuration (gunakan S3 untuk production)
  # backend "s3" {
  #   bucket         = "devops-len-tfstate"
  #   key            = "track-publisher/terraform.tfstate"
  #   region         = "ap-southeast-1"
  #   encrypt        = true
  #   dynamodb_table = "terraform-lock"
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "track-publisher"
      Environment = var.environment
      ManagedBy   = "terraform"
      Team        = "DevOps-LEN"
    }
  }
}

# =============================================================================
# Data Sources
# =============================================================================

# Ambil AMI Amazon Linux 2023 terbaru
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

# Availability Zones
data "aws_availability_zones" "available" {
  state = "available"
}

# =============================================================================
# VPC & Networking
# =============================================================================

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-public-subnet"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# =============================================================================
# Security Group — STRICT: Hanya port yang diperlukan
# =============================================================================

resource "aws_security_group" "track_publisher" {
  name        = "${var.project_name}-sg"
  description = "Security group untuk Track Publisher - hanya port WebSocket dan SSH yang diizinkan"
  vpc_id      = aws_vpc.main.id

  # --- Ingress Rules ---

  # SSH — hanya dari IP yang diizinkan (management)
  ingress {
    description = "SSH access dari IP admin"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.allowed_ssh_cidrs
  }

  # WebSocket port — hanya dari subnet internal atau CIDR tertentu
  ingress {
    description = "WebSocket (Track Publisher) port"
    from_port   = var.ws_port
    to_port     = var.ws_port
    protocol    = "tcp"
    cidr_blocks = var.allowed_ws_cidrs
  }

  # --- Egress Rules ---

  # Izinkan HTTPS keluar (untuk pulling images, OS updates)
  egress {
    description = "HTTPS outbound (ECR, updates)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Izinkan HTTP keluar (untuk package manager)
  egress {
    description = "HTTP outbound (package repos)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # DNS resolution
  egress {
    description = "DNS resolution"
    from_port   = 53
    to_port     = 53
    protocol    = "udp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-sg"
  }
}

# =============================================================================
# IAM Role — EC2 Instance Profile (least-privilege)
# =============================================================================

resource "aws_iam_role" "ec2_role" {
  name = "${var.project_name}-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

# Policy: Pull images dari ECR
resource "aws_iam_role_policy" "ecr_pull" {
  name = "${var.project_name}-ecr-pull"
  role = aws_iam_role.ec2_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchCheckLayerAvailability"
        ]
        Resource = "*"
      }
    ]
  })
}

# Policy: CloudWatch Logs
resource "aws_iam_role_policy" "cloudwatch_logs" {
  name = "${var.project_name}-cloudwatch-logs"
  role = aws_iam_role.ec2_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "${var.project_name}-ec2-profile"
  role = aws_iam_role.ec2_role.name
}

# =============================================================================
# ECR Repository — Container Registry
# =============================================================================

resource "aws_ecr_repository" "track_publisher" {
  name                 = var.project_name
  image_tag_mutability = "IMMUTABLE"   # Prevent tag overwrite (security)
  force_delete         = false

  image_scanning_configuration {
    scan_on_push = true   # Auto-scan setiap push (vulnerability detection)
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = "${var.project_name}-ecr"
  }
}

# Lifecycle policy — bersihkan old images
resource "aws_ecr_lifecycle_policy" "cleanup" {
  repository = aws_ecr_repository.track_publisher.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Hapus untagged images setelah 7 hari"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = {
          type = "expire"
        }
      },
      {
        rulePriority = 2
        description  = "Simpan hanya 10 tagged images terbaru"
        selection = {
          tagStatus   = "tagged"
          tagPrefixList = ["v"]
          countType   = "imageCountMoreThan"
          countNumber = 10
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}

# =============================================================================
# EC2 Instance — Track Publisher Host
# =============================================================================

resource "aws_instance" "track_publisher" {
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.track_publisher.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2_profile.name

  key_name = var.ssh_key_name

  # Enable IMDSv2 (mencegah SSRF attacks)
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"  # Wajib IMDSv2
    http_put_response_hop_limit = 1
  }

  # Encrypted root volume
  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    delete_on_termination = true

    tags = {
      Name = "${var.project_name}-root-volume"
    }
  }

  # User data: bootstrap Docker + run container
  user_data = base64encode(templatefile("${path.module}/templates/user_data.sh", {
    ecr_repo_url = aws_ecr_repository.track_publisher.repository_url
    aws_region   = var.aws_region
    ws_port      = var.ws_port
    image_tag    = var.image_tag
  }))

  tags = {
    Name = "${var.project_name}-instance"
  }
}
