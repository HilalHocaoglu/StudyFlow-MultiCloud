variable "aws_region" {
  type        = string
  description = "AWS region used for the API, database, functions, and private uploads."
  default     = "us-east-1"
}

variable "azure_tenant_id" {
  type        = string
  description = "Microsoft Entra tenant ID used by the API JWT authorizer and SPA configuration."
}

variable "web_origin" {
  type        = string
  description = "Azure static website origin used by API and upload CORS."
}

variable "entra_api_client_id" {
  type        = string
  description = "Entra API application client ID used as the JWT audience."
}

variable "entra_api_identifier_uri" {
  type        = string
  description = "Entra API identifier URI included in the API JWT audience."
}

variable "ga4_measurement_id" {
  type        = string
  description = "Public GA4 web stream Measurement ID, for example G-ABC123XYZ."

  validation {
    condition     = can(regex("^G-[A-Z0-9]+$", var.ga4_measurement_id))
    error_message = "Set a valid GA4 Measurement ID beginning with G-."
  }
}

variable "ga4_api_secret" {
  type        = string
  description = "GA4 Measurement Protocol secret, supplied only by the protected GitHub Actions secret."
  sensitive   = true
  ephemeral   = true
  default     = ""
}

variable "ga4_api_secret_version" {
  type        = number
  description = "Increase this value when rotating the write-only GA4 secret."
  default     = 1

  validation {
    condition     = var.ga4_api_secret_version >= 1 && var.ga4_api_secret_version == floor(var.ga4_api_secret_version)
    error_message = "Secret version must be a positive integer."
  }
}

variable "project_name" {
  type        = string
  description = "Short lower-case prefix for StudyFlow AWS resources."
  default     = "studyflow"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.project_name))
    error_message = "Use a 3-21 character lower-case resource prefix."
  }
}
