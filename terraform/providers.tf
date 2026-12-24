locals {
  tags = {
    Project             = var.project
    Environment         = var.environment
    ManagedBy           = "Terraform"
    ComplianceFramework = "NIST-800-171-CMMC-L2"
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = local.tags
  }
}
