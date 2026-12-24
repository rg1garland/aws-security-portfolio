variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project tag value and ECR repository name."
  type        = string
  default     = "aws-security-portfolio"
}

variable "environment" {
  description = "Environment tag value."
  type        = string
  default     = "demo"
}

variable "cluster_name" {
  description = "EKS cluster name, also used to prefix related resources."
  type        = string
  default     = "security-portfolio"

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{0,30}$", var.cluster_name))
    error_message = "Use 1-31 letters, digits or hyphens, starting with a letter."
  }
}

variable "vpc_cidr" {
  description = "VPC CIDR block (RFC 1918). Subnets are derived from it."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrsubnet(var.vpc_cidr, 8, 241))
    error_message = "Must be a valid CIDR block with room for /24 subnets, such as 10.0.0.0/16."
  }
}

variable "single_nat_gateway" {
  description = "true: one NAT gateway (cheaper demo). false: one per availability zone."
  type        = bool
  default     = true
}

variable "public_access_cidrs" {
  description = "CIDRs allowed to reach the public EKS API endpoint. Use your own address as a /32."
  type        = list(string)

  validation {
    condition = length(var.public_access_cidrs) > 0 && alltrue([
      for c in var.public_access_cidrs : can(cidrhost(c, 0)) && !endswith(c, "/0")
    ])
    error_message = "Provide at least one valid CIDR. A /0 range is not allowed."
  }
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version."
  type        = string
  default     = "1.36"
}

variable "node_instance_type" {
  description = "Worker node instance type (x86_64)."
  type        = string
  default     = "t3.medium"
}

variable "node_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 2

  validation {
    condition     = var.node_count >= 1 && var.node_count <= 4
    error_message = "Keep the demo between 1 and 4 nodes."
  }
}

variable "log_retention_days" {
  description = "CloudWatch retention for control plane and flow logs."
  type        = number
  default     = 7
}
