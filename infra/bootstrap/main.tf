locals {
  state_bucket_name       = "studyflow-tfstate-${data.aws_caller_identity.current.account_id}-${random_id.state_suffix.hex}"
  github_oidc_issuer      = "https://token.actions.githubusercontent.com"
  github_oidc_audience    = "sts.amazonaws.com"
  github_repository_parts = split("/", var.github_repository)
  github_oidc_repo        = "repo:${local.github_repository_parts[0]}@${var.github_owner_id}/${local.github_repository_parts[1]}@${var.github_repository_id}"
  github_pr_subject       = "${local.github_oidc_repo}:environment:terraform-plan"
  github_main_subject     = "${local.github_oidc_repo}:ref:refs/heads/main"
  web_origin              = trimsuffix(azurerm_storage_account.web.primary_web_endpoint, "/")
  api_identifier_uri      = one(azuread_application.api.identifier_uris)
  api_scope               = "${local.api_identifier_uri}/access_as_user"
}

resource "random_id" "state_suffix" {
  byte_length = 4
}

resource "random_id" "web_suffix" {
  byte_length = 4
}

resource "random_uuid" "api_identifier" {}
resource "random_uuid" "api_scope" {}

resource "aws_budgets_budget" "monthly" {
  name         = "studyflow-monthly-guardrail"
  budget_type  = "COST"
  limit_amount = "5"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 85
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.aws_budget_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.aws_budget_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.aws_budget_email]
  }

  lifecycle {
    ignore_changes = [
      billing_view_arn,
      filter_expression,
      metrics,
      tags_all,
    ]
  }
}

resource "azurerm_consumption_budget_subscription" "monthly" {
  name            = "studyflow-monthly-5usd"
  subscription_id = data.azurerm_subscription.current.id
  amount          = 5
  time_grain      = "Monthly"

  time_period {
    start_date = var.azure_budget_start_date
    end_date   = var.azure_budget_end_date
  }

  notification {
    enabled        = true
    operator       = "GreaterThan"
    threshold      = 85
    contact_emails = [var.azure_budget_email]
    contact_roles  = ["Owner"]
  }

  notification {
    enabled        = true
    operator       = "GreaterThan"
    threshold      = 100
    threshold_type = "Forecasted"
    contact_emails = [var.azure_budget_email]
    contact_roles  = ["Owner"]
  }
}

resource "aws_s3_bucket" "terraform_state" {
  bucket        = local.state_bucket_name
  force_destroy = false
  depends_on    = [aws_budgets_budget.monthly]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket                  = aws_s3_bucket.terraform_state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  rule { object_ownership = "BucketOwnerEnforced" }
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "azurerm_resource_group" "studyflow" {
  name       = "rg-studyflow-multicloud"
  location   = var.azure_location
  depends_on = [azurerm_consumption_budget_subscription.monthly]

  tags = {
    Project   = "StudyFlow"
    ManagedBy = "Terraform"
  }
}

resource "azurerm_storage_account" "web" {
  name                     = "stflow${random_id.web_suffix.hex}"
  resource_group_name      = azurerm_resource_group.studyflow.name
  location                 = var.azure_storage_location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  account_kind             = "StorageV2"

  https_traffic_only_enabled      = true
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false

  tags = {
    Project   = "StudyFlow"
    ManagedBy = "Terraform"
  }
}

resource "azurerm_storage_account_static_website" "web" {
  storage_account_id = azurerm_storage_account.web.id
  index_document     = "index.html"
  error_404_document = "index.html"
}

resource "azuread_application" "api" {
  display_name     = "StudyFlow Tasks API"
  sign_in_audience = "AzureADMyOrg"
  identifier_uris  = ["api://${var.azure_tenant_id}/${random_uuid.api_identifier.result}"]
  owners           = [data.azuread_client_config.current.object_id]
  depends_on       = [azurerm_consumption_budget_subscription.monthly]

  api {
    requested_access_token_version = 2
    oauth2_permission_scope {
      admin_consent_description  = "Allow the signed-in student to create and manage their StudyFlow tasks."
      admin_consent_display_name = "Access StudyFlow tasks"
      enabled                    = true
      id                         = random_uuid.api_scope.result
      type                       = "User"
      user_consent_description   = "Allow StudyFlow to manage your own study tasks and notes."
      user_consent_display_name  = "Manage your StudyFlow tasks"
      value                      = "access_as_user"
    }
  }
}

resource "azuread_application" "spa" {
  display_name     = "StudyFlow Web"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  single_page_application {
    redirect_uris = ["${local.web_origin}/"]
  }

  required_resource_access {
    resource_app_id = azuread_application.api.client_id
    resource_access {
      id   = random_uuid.api_scope.result
      type = "Scope"
    }
  }

  depends_on = [azurerm_storage_account_static_website.web]
}

resource "azuread_service_principal" "api" {
  client_id = azuread_application.api.client_id
}

resource "azuread_service_principal" "spa" {
  client_id = azuread_application.spa.client_id
}

resource "azuread_application" "github_deploy" {
  display_name     = "studyflow-github-deploy"
  owners           = [data.azuread_client_config.current.object_id]
  sign_in_audience = "AzureADMyOrg"
  depends_on       = [azurerm_consumption_budget_subscription.monthly]
}

resource "azuread_service_principal" "github_deploy" {
  client_id = azuread_application.github_deploy.client_id
}

resource "azuread_application_federated_identity_credential" "github_deploy_main" {
  application_id = azuread_application.github_deploy.id
  display_name   = "github-main-deploy"
  description    = "Storage-only deployment identity for main in ${var.github_repository}."
  audiences      = ["api://AzureADTokenExchange"]
  issuer         = local.github_oidc_issuer
  subject        = local.github_main_subject
}

resource "azurerm_role_assignment" "github_deploy_blob_writer" {
  scope                            = azurerm_storage_account.web.id
  role_definition_name             = "Storage Blob Data Contributor"
  principal_id                     = azuread_service_principal.github_deploy.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = local.github_oidc_issuer
  client_id_list = [local.github_oidc_audience]
  depends_on     = [aws_budgets_budget.monthly]
}

data "aws_iam_policy_document" "github_plan_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = [local.github_oidc_audience]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.github_pr_subject]
    }
  }
}

data "aws_iam_policy_document" "github_deploy_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = [local.github_oidc_audience]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.github_main_subject]
    }
  }
}

resource "aws_iam_role" "github_plan" {
  name                 = "studyflow-github-plan"
  assume_role_policy   = data.aws_iam_policy_document.github_plan_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role" "github_deploy" {
  name                 = "studyflow-github-deploy"
  assume_role_policy   = data.aws_iam_policy_document.github_deploy_trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "github_plan" {
  statement {
    sid       = "ReadStudyFlowResources"
    effect    = "Allow"
    resources = ["*"]
    actions = [
      "apigateway:GET", "budgets:ViewBudget", "dynamodb:DescribeTable", "dynamodb:DescribeContinuousBackups", "dynamodb:DescribeTimeToLive", "dynamodb:ListTagsOfResource",
      "iam:GetRole", "iam:GetRolePolicy", "iam:ListAttachedRolePolicies", "iam:ListRolePolicies",
      "lambda:GetFunction", "lambda:GetFunctionConfiguration", "lambda:GetPolicy", "lambda:ListTags",
      "logs:DescribeLogGroups", "logs:ListTagsForResource", "ssm:DescribeParameters", "sts:GetCallerIdentity"
    ]
  }

  statement {
    sid       = "ReadStudyFlowLambdaMetadata"
    effect    = "Allow"
    actions   = ["lambda:GetFunctionCodeSigningConfig", "lambda:ListVersionsByFunction"]
    resources = ["arn:${data.aws_partition.current.partition}:lambda:${var.aws_region}:${data.aws_caller_identity.current.account_id}:function:studyflow-*"]
  }

  statement {
    sid    = "ReadStudyFlowUploadBucketSettings"
    effect = "Allow"
    actions = [
      "s3:GetAccelerateConfiguration", "s3:GetAnalyticsConfiguration", "s3:GetBucketAcl", "s3:GetBucketCORS",
      "s3:GetBucketLocation", "s3:GetBucketLogging", "s3:GetBucketNotification", "s3:GetBucketObjectLockConfiguration",
      "s3:GetBucketOwnershipControls", "s3:GetBucketPolicy", "s3:GetBucketPolicyStatus", "s3:GetBucketPublicAccessBlock",
      "s3:GetBucketRequestPayment", "s3:GetBucketTagging", "s3:GetBucketVersioning", "s3:GetBucketWebsite",
      "s3:GetEncryptionConfiguration", "s3:GetIntelligentTieringConfiguration", "s3:GetInventoryConfiguration",
      "s3:GetLifecycleConfiguration", "s3:GetMetricsConfiguration", "s3:GetReplicationConfiguration", "s3:ListBucket"
    ]
    resources = ["arn:${data.aws_partition.current.partition}:s3:::studyflow-uploads-*"]
  }

  statement {
    sid       = "ReadStudyFlowParametersWithoutDecrypting"
    effect    = "Allow"
    actions   = ["ssm:GetParameter", "ssm:ListTagsForResource"]
    resources = ["arn:${data.aws_partition.current.partition}:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/studyflow/*"]
  }

  statement {
    sid       = "ReadAppTerraformState"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:ListBucket"]
    resources = [aws_s3_bucket.terraform_state.arn, "${aws_s3_bucket.terraform_state.arn}/studyflow/app/*"]
  }

  statement {
    sid       = "LockAppTerraformState"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.terraform_state.arn}/studyflow/app/*.tflock"]
  }

  statement {
    sid       = "LocateAppTerraformStateBucket"
    effect    = "Allow"
    actions   = ["s3:GetBucketLocation", "s3:GetBucketVersioning"]
    resources = [aws_s3_bucket.terraform_state.arn]
  }
}

resource "aws_iam_policy" "github_plan" {
  name   = "studyflow-github-plan-read"
  policy = data.aws_iam_policy_document.github_plan.json
}

resource "aws_iam_role_policy_attachment" "github_plan" {
  role       = aws_iam_role.github_plan.name
  policy_arn = aws_iam_policy.github_plan.arn
}

data "aws_iam_policy_document" "github_deploy" {
  statement {
    sid    = "ManageStudyFlowHttpApi"
    effect = "Allow"
    actions = [
      "apigateway:DELETE", "apigateway:GET", "apigateway:PATCH", "apigateway:POST", "apigateway:PUT", "apigateway:TagResource", "apigateway:UntagResource"
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:apigateway:${var.aws_region}::/apis",
      "arn:${data.aws_partition.current.partition}:apigateway:${var.aws_region}::/apis/*",
      "arn:${data.aws_partition.current.partition}:apigateway:${var.aws_region}::/tags/*"
    ]
  }

  statement {
    sid    = "ManageStudyFlowLambda"
    effect = "Allow"
    actions = [
      "lambda:AddPermission", "lambda:CreateFunction", "lambda:DeleteFunction", "lambda:GetFunction",
      "lambda:DeleteFunctionConcurrency", "lambda:GetFunctionCodeSigningConfig", "lambda:GetFunctionConfiguration", "lambda:GetPolicy",
      "lambda:ListTags", "lambda:ListVersionsByFunction", "lambda:PutFunctionConcurrency", "lambda:RemovePermission",
      "lambda:TagResource", "lambda:UntagResource", "lambda:UpdateFunctionCode", "lambda:UpdateFunctionConfiguration",
      "logs:CreateLogGroup", "logs:DeleteLogGroup",
      "logs:ListTagsForResource", "logs:PutRetentionPolicy", "logs:TagResource", "logs:UntagResource"
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:lambda:${var.aws_region}:${data.aws_caller_identity.current.account_id}:function:studyflow-*",
      "arn:${data.aws_partition.current.partition}:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/studyflow-*",
      "arn:${data.aws_partition.current.partition}:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/studyflow-*:log-stream:*"
    ]
  }

  statement {
    sid       = "ListStudyFlowLambdaLogGroups"
    effect    = "Allow"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
  }

  statement {
    sid    = "ManageStudyFlowTables"
    effect = "Allow"
    actions = [
      "dynamodb:CreateTable", "dynamodb:DeleteTable", "dynamodb:DescribeTable", "dynamodb:DescribeContinuousBackups", "dynamodb:DescribeTimeToLive", "dynamodb:ListTagsOfResource",
      "dynamodb:TagResource", "dynamodb:UntagResource", "dynamodb:UpdateTable"
    ]
    resources = ["arn:${data.aws_partition.current.partition}:dynamodb:${var.aws_region}:${data.aws_caller_identity.current.account_id}:table/studyflow-*"]
  }

  statement {
    sid    = "ManageStudyFlowUploadBucket"
    effect = "Allow"
    actions = [
      "s3:CreateBucket", "s3:DeleteBucket",
      "s3:GetAccelerateConfiguration", "s3:GetAnalyticsConfiguration", "s3:GetBucketAcl", "s3:GetBucketCORS",
      "s3:GetBucketLocation", "s3:GetBucketLogging", "s3:GetBucketNotification", "s3:GetBucketObjectLockConfiguration",
      "s3:GetBucketOwnershipControls", "s3:GetBucketPolicy", "s3:GetBucketPolicyStatus", "s3:GetBucketPublicAccessBlock",
      "s3:GetBucketRequestPayment", "s3:GetBucketTagging", "s3:GetBucketVersioning", "s3:GetBucketWebsite",
      "s3:GetEncryptionConfiguration", "s3:GetIntelligentTieringConfiguration", "s3:GetInventoryConfiguration",
      "s3:GetLifecycleConfiguration", "s3:GetMetricsConfiguration", "s3:GetReplicationConfiguration", "s3:ListBucket",
      "s3:PutBucketCORS", "s3:PutBucketNotification", "s3:PutBucketOwnershipControls", "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketTagging", "s3:PutEncryptionConfiguration", "s3:PutLifecycleConfiguration"
    ]
    resources = ["arn:${data.aws_partition.current.partition}:s3:::studyflow-uploads-*"]
  }

  statement {
    sid       = "ManageStudyFlowUploadObjects"
    effect    = "Allow"
    actions   = ["s3:AbortMultipartUpload", "s3:DeleteObject", "s3:GetObject", "s3:PutObject"]
    resources = ["arn:${data.aws_partition.current.partition}:s3:::studyflow-uploads-*/*"]
  }

  statement {
    sid    = "CreateBoundedStudyFlowExecutionRoles"
    effect = "Allow"
    actions = [
      "iam:CreateRole"
    ]
    resources = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:role/studyflow-*"]

    condition {
      test     = "ArnEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.lambda_execution_boundary.arn]
    }
  }

  statement {
    sid    = "ManageStudyFlowExecutionRoles"
    effect = "Allow"
    actions = [
      "iam:DeleteRole", "iam:DeleteRolePolicy", "iam:GetRole", "iam:GetRolePolicy", "iam:ListAttachedRolePolicies",
      "iam:ListRolePolicies", "iam:PutRolePolicy",
      "iam:TagRole", "iam:UntagRole", "iam:UpdateAssumeRolePolicy"
    ]
    resources = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:role/studyflow-*"]
  }

  statement {
    sid       = "PassOnlyStudyFlowRolesToLambda"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:role/studyflow-*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  statement {
    sid       = "DescribeStudyFlowParameterMetadata"
    effect    = "Allow"
    actions   = ["ssm:DescribeParameters"]
    resources = ["*"]
  }

  statement {
    sid       = "ManageStudyFlowSecureParameter"
    effect    = "Allow"
    actions   = ["ssm:AddTagsToResource", "ssm:DeleteParameter", "ssm:GetParameter", "ssm:ListTagsForResource", "ssm:PutParameter", "ssm:RemoveTagsFromResource"]
    resources = ["arn:${data.aws_partition.current.partition}:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/studyflow/*"]
  }

  statement {
    sid       = "EncryptStudyFlowSecureParameter"
    effect    = "Allow"
    actions   = ["kms:Encrypt"]
    resources = ["arn:${data.aws_partition.current.partition}:kms:${var.aws_region}:${data.aws_caller_identity.current.account_id}:key/*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.aws_region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "ManageAppTerraformState"
    effect    = "Allow"
    actions   = ["s3:DeleteObject", "s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"]
    resources = ["${aws_s3_bucket.terraform_state.arn}/studyflow/app/*"]
  }

  statement {
    sid       = "ListAppTerraformState"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.terraform_state.arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["studyflow/app/*"]
    }
  }
}

data "aws_iam_policy_document" "lambda_execution_boundary" {
  statement {
    sid    = "StudyFlowRuntimeMaximumPermissions"
    effect = "Allow"
    actions = [
      "dynamodb:DeleteItem", "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:Query", "dynamodb:UpdateItem",
      "logs:CreateLogStream", "logs:PutLogEvents", "s3:GetObject", "s3:PutObject", "ssm:GetParameter"
    ]
    resources = [
      "arn:${data.aws_partition.current.partition}:dynamodb:${var.aws_region}:${data.aws_caller_identity.current.account_id}:table/studyflow-*",
      "arn:${data.aws_partition.current.partition}:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/studyflow-*:*",
      "arn:${data.aws_partition.current.partition}:s3:::studyflow-uploads-*/*",
      "arn:${data.aws_partition.current.partition}:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/studyflow/*"
    ]
  }

  statement {
    sid       = "DecryptStudyFlowParameterOnlyThroughSsm"
    effect    = "Allow"
    actions   = ["kms:Decrypt"]
    resources = ["arn:${data.aws_partition.current.partition}:kms:${var.aws_region}:${data.aws_caller_identity.current.account_id}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.aws_region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "lambda_execution_boundary" {
  name        = "studyflow-lambda-execution-boundary"
  description = "Maximum permissions for StudyFlow Lambda execution roles."
  policy      = data.aws_iam_policy_document.lambda_execution_boundary.json
}

resource "aws_iam_policy" "github_deploy" {
  name   = "studyflow-github-deploy"
  policy = data.aws_iam_policy_document.github_deploy.json
}

resource "aws_iam_role_policy_attachment" "github_deploy" {
  role       = aws_iam_role.github_deploy.name
  policy_arn = aws_iam_policy.github_deploy.arn
}
