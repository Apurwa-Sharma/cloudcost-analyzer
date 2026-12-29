resource "aws_security_group" "alb" {
  name        = var.alb_security_group_name
  description = "Public HTTP and HTTPS entry point for the Cloud Cost Analyzer ALB"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = var.alb_security_group_name
  }
}

resource "aws_security_group" "worker_nodes" {
  name        = var.worker_security_group_name
  description = "Private EKS worker-node and pod traffic for the Cloud Cost Analyzer"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = var.worker_security_group_name
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  description       = "Allow public HTTP to the ALB"
}

resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  description       = "Allow public HTTPS to the ALB"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_application_targets" {
  for_each = {
    for port in var.application_target_ports : tostring(port) => port
  }

  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.worker_nodes.id
  from_port                    = each.value
  to_port                      = each.value
  ip_protocol                  = "tcp"
  description                  = "Allow ALB traffic to IP targets on application port ${each.key}"
}

resource "aws_vpc_security_group_ingress_rule" "worker_from_alb" {
  for_each = {
    for port in var.application_target_ports : tostring(port) => port
  }

  security_group_id            = aws_security_group.worker_nodes.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = each.value
  to_port                      = each.value
  ip_protocol                  = "tcp"
  description                  = "Allow ALB traffic to IP targets on application port ${each.key}"
}

resource "aws_vpc_security_group_ingress_rule" "worker_node_and_pod_traffic" {
  security_group_id            = aws_security_group.worker_nodes.id
  referenced_security_group_id = aws_security_group.worker_nodes.id
  ip_protocol                  = "-1"
  description                  = "Allow node-to-node and VPC CNI pod traffic between workers"
}

resource "aws_vpc_security_group_egress_rule" "worker_ipv4_egress" {
  security_group_id = aws_security_group.worker_nodes.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Allow private workers to reach EKS, ECR, and external services through the NAT Gateway"
}
