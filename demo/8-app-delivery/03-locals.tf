locals {
  account_id = data.aws_caller_identity.current.account_id

  tags = {
    Environment = "demo"
    ManagedBy   = "Terraform"
    Project     = "terraform-env-demo/demo/8-app-delivery"
  }
}
