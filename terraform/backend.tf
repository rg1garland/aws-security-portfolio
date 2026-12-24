# Partial configuration: supply the bucket and region at init time.
#   terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {
    key          = "security-portfolio/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
