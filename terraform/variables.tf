# =============================================================================
# Terraform Variables
# =============================================================================

variable "aws_region" {
  description = "AWS Region untuk deployment"
  type        = string
  default     = "ap-southeast-1"  # Singapore — terdekat dari Indonesia
}

variable "project_name" {
  description = "Nama project (digunakan sebagai prefix resource)"
  type        = string
  default     = "track-publisher"
}

variable "environment" {
  description = "Environment name (dev, staging, production)"
  type        = string
  default     = "simulation"

  validation {
    condition     = contains(["dev", "staging", "simulation", "production"], var.environment)
    error_message = "Environment harus salah satu dari: dev, staging, simulation, production."
  }
}

variable "vpc_cidr" {
  description = "CIDR block untuk VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "CIDR block untuk public subnet"
  type        = string
  default     = "10.0.1.0/24"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t2.micro"  # Free Tier eligible
}

variable "ssh_key_name" {
  description = "Nama SSH key pair yang sudah ada di AWS"
  type        = string
  default     = "track-publisher-key"
}

variable "ws_port" {
  description = "Port WebSocket yang digunakan oleh Track Publisher"
  type        = number
  default     = 8765
}

variable "image_tag" {
  description = "Tag Docker image yang akan di-deploy"
  type        = string
  default     = "latest"
}

variable "allowed_ssh_cidrs" {
  description = "List CIDR yang diizinkan SSH (batasi ke IP admin saja!)"
  type        = list(string)
  default     = ["0.0.0.0/0"]  # ⚠️  GANTI di production!

  # Di production, gunakan IP spesifik:
  # default = ["203.0.113.50/32"]
}

variable "allowed_ws_cidrs" {
  description = "List CIDR yang diizinkan mengakses WebSocket port"
  type        = list(string)
  default     = ["0.0.0.0/0"]  # ⚠️  GANTI di production!

  # Di production, gunakan subnet internal:
  # default = ["10.0.0.0/16"]
}
