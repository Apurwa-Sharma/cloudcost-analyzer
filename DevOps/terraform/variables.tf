variable "aws_region" {
  description = "AWS region for infrastructure"
  type        = string
  default     = "ap-south-1"
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the project VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for the two public subnets, one per Availability Zone"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]

  validation {
    condition     = length(var.public_subnet_cidrs) == 2
    error_message = "Exactly two public subnet CIDRs are required."
  }
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for the two private subnets, one per Availability Zone"
  type        = list(string)
  default     = ["10.0.11.0/24", "10.0.12.0/24"]

  validation {
    condition     = length(var.private_subnet_cidrs) == 2
    error_message = "Exactly two private subnet CIDRs are required."
  }
}

variable "cluster_name" {
  description = "Cluster name used for VPC and Kubernetes subnet tags"
  type        = string
  default     = "cloudcost-analyzer"
}

variable "application_target_ports" {
  description = "TCP ports exposed by IP-mode application targets behind the ALB"
  type        = list(number)
  default     = [80, 8000]

  validation {
    condition = length(var.application_target_ports) > 0 && (
      length(distinct(var.application_target_ports)) == length(var.application_target_ports) &&
      alltrue([
        for port in var.application_target_ports :
        port >= 1 && port <= 65535 && port == floor(port)
      ])
    )
    error_message = "Application target ports must be unique integer TCP ports between 1 and 65535."
  }
}

variable "alb_security_group_name" {
  description = "Name assigned to the public ALB security group"
  type        = string
  default     = "cloudcost-analyzer-alb"
}

variable "worker_security_group_name" {
  description = "Name assigned to the private worker-node security group"
  type        = string
  default     = "cloudcost-analyzer-workers"
}

variable "kubernetes_version" {
  description = "Kubernetes version for the EKS control plane and managed node group"
  type        = string
  default     = "1.37"
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "Trusted IPv4 CIDR blocks allowed to reach the public EKS API endpoint"
  type        = list(string)
  default     = ["13.232.78.101/32"]

  validation {
    condition = length(var.cluster_endpoint_public_access_cidrs) > 0 && alltrue([
      for cidr in var.cluster_endpoint_public_access_cidrs : can(cidrnetmask(cidr))
    ])
    error_message = "Provide at least one valid IPv4 CIDR for public EKS API access."
  }
}

variable "node_instance_type" {
  description = "EC2 instance type used by the EKS managed node group"
  type        = string
  default     = "t3.medium"
}

variable "node_group_desired_size" {
  description = "Desired number of EKS managed worker nodes"
  type        = number
  default     = 2

  validation {
    condition     = var.node_group_desired_size >= 1 && var.node_group_desired_size == floor(var.node_group_desired_size)
    error_message = "Desired node count must be a positive whole number."
  }
}

variable "node_group_min_size" {
  description = "Minimum number of EKS managed worker nodes"
  type        = number
  default     = 1

  validation {
    condition     = var.node_group_min_size >= 1 && var.node_group_min_size == floor(var.node_group_min_size)
    error_message = "Minimum node count must be a positive whole number."
  }
}

variable "node_group_max_size" {
  description = "Maximum number of EKS managed worker nodes"
  type        = number
  default     = 3

  validation {
    condition = var.node_group_max_size >= var.node_group_min_size && (
      var.node_group_max_size >= var.node_group_desired_size &&
      var.node_group_max_size == floor(var.node_group_max_size)
    )
    error_message = "Maximum node count must be a whole number at least as large as minimum and desired counts."
  }
}

variable "node_disk_size_gb" {
  description = "Encrypted gp3 root-volume size for each EKS worker node"
  type        = number
  default     = 20

  validation {
    condition     = var.node_disk_size_gb >= 1 && var.node_disk_size_gb == floor(var.node_disk_size_gb)
    error_message = "Worker root-volume size must be a positive whole number of GiB."
  }
}

variable "node_labels" {
  description = "Kubernetes labels assigned to EKS managed worker nodes"
  type        = map(string)
  default = {
    workload = "cloudcost-analyzer"
    role     = "worker"
  }
}

variable "eks_control_plane_log_retention_days" {
  description = "CloudWatch retention period for EKS control-plane logs"
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.eks_control_plane_log_retention_days)
    error_message = "Use a supported CloudWatch Logs retention period."
  }
}