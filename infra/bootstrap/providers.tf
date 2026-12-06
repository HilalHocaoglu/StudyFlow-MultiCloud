provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "StudyFlow"
      ManagedBy = "Terraform"
      Part      = "bootstrap"
    }
  }
}

provider "azurerm" {
  features {}

  subscription_id     = var.azure_subscription_id
  storage_use_azuread = true
}

provider "azuread" {
  tenant_id = var.azure_tenant_id
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "azurerm_subscription" "current" {}
data "azuread_client_config" "current" {}

