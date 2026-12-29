output "frontend_ecr_url" {
  description = "Frontend ECR repository URL"
  value       = aws_ecr_repository.frontend.repository_url
}

output "backend_ecr_url" {
  description = "Backend ECR repository URL"
  value       = aws_ecr_repository.backend.repository_url
}

output "vpc_id" {
  description = "ID of the Cloud Cost Analyzer VPC"
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "IDs of the public subnets across the selected Availability Zones"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "IDs of the private subnets intended for EKS worker nodes"
  value       = aws_subnet.private[*].id
}

output "availability_zones" {
  description = "Availability Zones used by the public and private subnets"
  value       = local.availability_zones
}

output "nat_gateway_id" {
  description = "ID of the single NAT Gateway serving both private subnets"
  value       = aws_nat_gateway.main.id
}

output "alb_security_group_id" {
  description = "ID of the public ALB security group"
  value       = aws_security_group.alb.id
}

output "worker_node_security_group_id" {
  description = "ID of the private EKS worker-node security group"
  value       = aws_security_group.worker_nodes.id
}

output "eks_cluster_role_arn" {
  description = "ARN of the IAM role for the EKS control plane"
  value       = aws_iam_role.eks_cluster.arn
}

output "eks_worker_node_role_arn" {
  description = "ARN of the IAM role for EKS managed worker nodes"
  value       = aws_iam_role.eks_worker_nodes.arn
}

output "ebs_csi_role_arn" {
  description = "ARN of the EBS CSI driver Pod Identity role"
  value       = aws_iam_role.ebs_csi.arn
}

output "aws_load_balancer_controller_role_arn" {
  description = "ARN of the AWS Load Balancer Controller Pod Identity role"
  value       = aws_iam_role.aws_load_balancer_controller.arn
}

output "aws_load_balancer_controller_policy_version" {
  description = "Controller release version matching the attached official IAM policy"
  value       = local.aws_load_balancer_controller_version
}

output "backend_scanner_role_arn" {
  description = "ARN of the read-only backend scanner Pod Identity role"
  value       = aws_iam_role.backend_scanner.arn
}

output "eks_cluster_name" {
  description = "Name of the EKS cluster"
  value       = aws_eks_cluster.main.name
}

output "eks_cluster_arn" {
  description = "ARN of the EKS cluster"
  value       = aws_eks_cluster.main.arn
}

output "eks_cluster_endpoint" {
  description = "API endpoint for the EKS cluster"
  value       = aws_eks_cluster.main.endpoint
}

output "eks_cluster_certificate_authority_data" {
  description = "Base64-encoded certificate authority data for the EKS cluster"
  value       = aws_eks_cluster.main.certificate_authority[0].data
}

output "eks_node_group_name" {
  description = "Name of the EKS managed node group"
  value       = aws_eks_node_group.workers.node_group_name
}