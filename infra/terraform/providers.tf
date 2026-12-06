provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "StudyFlow"
      ManagedBy = "Terraform"
      Part      = "application"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

