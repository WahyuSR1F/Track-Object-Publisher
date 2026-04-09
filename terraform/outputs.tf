# =============================================================================
# Terraform Outputs
# =============================================================================

output "instance_public_ip" {
  description = "Public IP address dari EC2 instance"
  value       = aws_instance.track_publisher.public_ip
}

output "instance_id" {
  description = "EC2 Instance ID"
  value       = aws_instance.track_publisher.id
}

output "websocket_endpoint" {
  description = "WebSocket endpoint URL"
  value       = "ws://${aws_instance.track_publisher.public_ip}:${var.ws_port}"
}

output "ecr_repository_url" {
  description = "ECR Repository URL"
  value       = aws_ecr_repository.track_publisher.repository_url
}

output "security_group_id" {
  description = "Security Group ID"
  value       = aws_security_group.track_publisher.id
}

output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.main.id
}
