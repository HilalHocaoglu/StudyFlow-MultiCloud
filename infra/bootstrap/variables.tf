variable "aws_region" {
  type        = string
  description = "AWS region for the state bucket and project resources."
  default     = "us-east-1"
}

variable "aws_budget_email" {
  type        = string
  description = "AWS account contact email approved for the $5 monthly budget alerts."
  sensitive   = true

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.aws_budget_email))
    error_message = "Set the approved AWS account contact email for budget notifications."
  }
}

variable "azure_subscription_id" {
  type        = string
  description = "Azure subscription ID that owns the StudyFlow resources."
}

variable "azure_tenant_id" {
  type        = string
  description = "Microsoft Entra tenant ID used for app registrations and GitHub OIDC."
}

variable "azure_budget_email" {
  type        = string
  description = "Approved email recipient for the USD 5 Azure budget notifications."
  sensitive   = true

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.azure_budget_email))
    error_message = "Set a valid, approved email address for Azure budget notifications."
  }
}

variable "azure_location" {
  type        = string
  description = "Azure region metadata for the project resource group."
  default     = "eastus"
}

variable "azure_storage_location" {
  type        = string
  description = "Allowed Azure region for the static website storage account."
  default     = "swedencentral"
}

variable "azure_budget_start_date" {
  type        = string
  description = "UTC start date for the first Azure budget period, formatted YYYY-MM-DDTHH:MM:SSZ."
  default     = "2026-12-01T00:00:00Z"
}

variable "azure_budget_end_date" {
  type        = string
  description = "UTC end date for the Azure budget, formatted YYYY-MM-DDTHH:MM:SSZ."
  default     = "2027-11-30T23:59:59Z"
}

variable "github_repository" {
  type        = string
  description = "Owner/repository slug trusted for GitHub Actions OIDC."
  default     = "HilalHocaoglu/StudyFlow-MultiCloud"

  validation {
    condition     = can(regex("^[^/]+/[^/]+$", var.github_repository))
    error_message = "Set the GitHub repository as owner/name."
  }
}

variable "github_owner_id" {
  type        = string
  description = "Immutable GitHub owner ID included in this repository's OIDC subject."
  default     = "133029216"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_owner_id))
    error_message = "Set the numeric GitHub owner ID."
  }
}

variable "github_repository_id" {
  type        = string
  description = "Immutable GitHub repository ID included in this repository's OIDC subject."
  default     = "1481848940"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "Set the numeric GitHub repository ID."
  }
}

