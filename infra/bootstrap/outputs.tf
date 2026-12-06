output "state_bucket_name" {
  description = "Private S3 bucket used by both Terraform remote backends."
  value       = aws_s3_bucket.terraform_state.bucket
}

output "state_bucket_region" {
  description = "AWS region containing the remote state bucket."
  value       = var.aws_region
}

output "aws_plan_role_arn" {
  description = "Read-only GitHub OIDC role for pull-request plans."
  value       = aws_iam_role.github_plan.arn
}

output "aws_deploy_role_arn" {
  description = "Scoped GitHub OIDC role for deployments from main."
  value       = aws_iam_role.github_deploy.arn
}

output "aws_lambda_execution_boundary_arn" {
  description = "Permissions boundary required by StudyFlow Lambda execution roles."
  value       = aws_iam_policy.lambda_execution_boundary.arn
}

output "azure_subscription_id" {
  description = "Azure subscription ID configured for the project."
  value       = data.azurerm_subscription.current.subscription_id
}

output "azure_tenant_id" {
  description = "Microsoft Entra tenant ID configured for the project."
  value       = data.azuread_client_config.current.tenant_id
}

output "azure_resource_group_name" {
  description = "Azure resource group dedicated to StudyFlow."
  value       = azurerm_resource_group.studyflow.name
}

output "azure_static_website_url" {
  description = "Public URL of the Azure-hosted browser application."
  value       = azurerm_storage_account.web.primary_web_endpoint
}

output "azure_static_website_origin" {
  description = "Origin used by Entra redirect and AWS API/upload CORS."
  value       = local.web_origin
}

output "azure_storage_account_name" {
  description = "Storage account serving the static site from $web."
  value       = azurerm_storage_account.web.name
}

output "azure_deploy_client_id" {
  description = "Entra client ID for the GitHub main-branch storage deployment identity."
  value       = azuread_application.github_deploy.client_id
}

output "entra_api_client_id" {
  description = "API application client ID used as the AWS JWT audience."
  value       = azuread_application.api.client_id
}

output "entra_api_identifier_uri" {
  description = "Identifier URI used by the API app registration."
  value       = local.api_identifier_uri
}

output "entra_api_scope" {
  description = "Delegated API scope requested by the browser app."
  value       = local.api_scope
}

output "entra_spa_client_id" {
  description = "Public client ID configured in the browser application."
  value       = azuread_application.spa.client_id
}

output "github_plan_oidc_subject" {
  description = "Immutable GitHub OIDC subject trusted by the read-only plan role."
  value       = local.github_pr_subject
}

output "github_deploy_oidc_subject" {
  description = "Immutable GitHub OIDC subject trusted by the main-branch deploy identities."
  value       = local.github_main_subject
}
