locals {
  web_origin                    = trimsuffix(var.web_origin, "/")
  lambda_execution_boundary_arn = "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:policy/studyflow-lambda-execution-boundary"
}

resource "random_id" "uploads_suffix" {
  byte_length = 4
}

resource "aws_dynamodb_table" "tasks" {
  name         = "${var.project_name}-tasks"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "userId"
  range_key    = "recordId"

  attribute {
    name = "userId"
    type = "S"
  }

  attribute {
    name = "recordId"
    type = "S"
  }

  tags = {
    Project   = "StudyFlow"
    ManagedBy = "Terraform"
  }
}

resource "aws_s3_bucket" "uploads" {
  bucket        = "${var.project_name}-uploads-${data.aws_caller_identity.current.account_id}-${random_id.uploads_suffix.hex}"
  force_destroy = true

  tags = {
    Project   = "StudyFlow"
    ManagedBy = "Terraform"
  }
}

resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    id     = "expire-demo-notes"
    status = "Enabled"

    filter {}

    expiration {
      days = 14
    }
  }
}

resource "aws_s3_bucket_cors_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  cors_rule {
    allowed_headers = ["*"]
    allowed_methods = ["POST"]
    allowed_origins = [local.web_origin]
    max_age_seconds = 3600
  }
}

data "archive_file" "api" {
  type        = "zip"
  source_file = "${path.module}/../../app/api/handler.py"
  output_path = "${path.module}/.studyflow-api.zip"
}

data "archive_file" "processor" {
  type        = "zip"
  source_file = "${path.module}/../../app/processor/handler.py"
  output_path = "${path.module}/.studyflow-processor.zip"
}

resource "aws_cloudwatch_log_group" "api" {
  name              = "/aws/lambda/${var.project_name}-api"
  retention_in_days = 3
}

resource "aws_cloudwatch_log_group" "processor" {
  name              = "/aws/lambda/${var.project_name}-upload-processor"
  retention_in_days = 3
}

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "api" {
  name                 = "${var.project_name}-api-execution"
  assume_role_policy   = data.aws_iam_policy_document.lambda_assume_role.json
  permissions_boundary = local.lambda_execution_boundary_arn
}

data "aws_iam_policy_document" "api_access" {
  statement {
    sid    = "ManageOwnTaskRecords"
    effect = "Allow"
    actions = [
      "dynamodb:DeleteItem",
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:Query",
      "dynamodb:UpdateItem"
    ]
    resources = [aws_dynamodb_table.tasks.arn]
  }

  statement {
    sid       = "CreateShortLivedPrivateUploadForms"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/*"]
  }

  statement {
    sid       = "WriteShortLivedFunctionLogs"
    effect    = "Allow"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.api.arn}:*"]
  }
}

resource "aws_iam_role_policy" "api_access" {
  name   = "${var.project_name}-api-access"
  role   = aws_iam_role.api.id
  policy = data.aws_iam_policy_document.api_access.json
}

resource "aws_lambda_function" "api" {
  function_name                  = "${var.project_name}-api"
  description                    = "Entra-authenticated StudyFlow task API."
  role                           = aws_iam_role.api.arn
  handler                        = "handler.lambda_handler"
  runtime                        = "python3.13"
  filename                       = data.archive_file.api.output_path
  source_code_hash               = data.archive_file.api.output_base64sha256
  memory_size                    = 128
  timeout                        = 10
  reserved_concurrent_executions = 5

  environment {
    variables = {
      TASKS_TABLE    = aws_dynamodb_table.tasks.name
      UPLOADS_BUCKET = aws_s3_bucket.uploads.bucket
      WEB_ORIGIN     = local.web_origin
    }
  }

  depends_on = [
    aws_iam_role_policy.api_access,
    aws_cloudwatch_log_group.api
  ]
}

resource "aws_iam_role" "processor" {
  name                 = "${var.project_name}-processor-execution"
  assume_role_policy   = data.aws_iam_policy_document.lambda_assume_role.json
  permissions_boundary = local.lambda_execution_boundary_arn
}

data "aws_iam_policy_document" "processor_access" {
  statement {
    sid    = "AttachNoteMetadataToTaskRecords"
    effect = "Allow"
    actions = [
      "dynamodb:PutItem",
      "dynamodb:UpdateItem"
    ]
    resources = [aws_dynamodb_table.tasks.arn]
  }

  statement {
    sid       = "ReadUploadedObjectMetadata"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/*"]
  }

  statement {
    sid       = "ReadAnalyticsSecretThroughParameterStore"
    effect    = "Allow"
    actions   = ["ssm:GetParameter"]
    resources = [aws_ssm_parameter.ga4_secret.arn]
  }

  statement {
    sid       = "DecryptSecureStringOnlyThroughSsm"
    effect    = "Allow"
    actions   = ["kms:Decrypt"]
    resources = ["arn:${data.aws_partition.current.partition}:kms:${var.aws_region}:${data.aws_caller_identity.current.account_id}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.aws_region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "WriteShortLivedFunctionLogs"
    effect    = "Allow"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.processor.arn}:*"]
  }
}

resource "aws_iam_role_policy" "processor_access" {
  name   = "${var.project_name}-processor-access"
  role   = aws_iam_role.processor.id
  policy = data.aws_iam_policy_document.processor_access.json
}

resource "aws_ssm_parameter" "ga4_secret" {
  name        = "/${var.project_name}/ga4/api-secret"
  description = "GA4 Measurement Protocol secret for the upload event function."
  type        = "SecureString"
  tier        = "Standard"
  key_id      = "alias/aws/ssm"

  value_wo         = var.ga4_api_secret != "" ? var.ga4_api_secret : "plan-placeholder-not-for-deploy"
  value_wo_version = var.ga4_api_secret_version

  tags = {
    Project   = "StudyFlow"
    ManagedBy = "Terraform"
  }
}

resource "aws_lambda_function" "processor" {
  function_name                  = "${var.project_name}-upload-processor"
  description                    = "Processes S3 ObjectCreated notifications and sends the GA4 event."
  role                           = aws_iam_role.processor.arn
  handler                        = "handler.lambda_handler"
  runtime                        = "python3.13"
  filename                       = data.archive_file.processor.output_path
  source_code_hash               = data.archive_file.processor.output_base64sha256
  memory_size                    = 128
  timeout                        = 10
  reserved_concurrent_executions = 2

  environment {
    variables = {
      TASKS_TABLE          = aws_dynamodb_table.tasks.name
      GA4_SECRET_PARAMETER = aws_ssm_parameter.ga4_secret.name
      GA4_MEASUREMENT_ID   = var.ga4_measurement_id
    }
  }

  depends_on = [
    aws_iam_role_policy.processor_access,
    aws_cloudwatch_log_group.processor
  ]
}

resource "aws_lambda_permission" "allow_upload_bucket" {
  statement_id   = "AllowStudyFlowS3ObjectCreated"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.processor.function_name
  principal      = "s3.amazonaws.com"
  source_arn     = aws_s3_bucket.uploads.arn
  source_account = data.aws_caller_identity.current.account_id
}

resource "aws_s3_bucket_notification" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.processor.arn
    events              = ["s3:ObjectCreated:*"]
  }

  depends_on = [aws_lambda_permission.allow_upload_bucket]
}

resource "aws_apigatewayv2_api" "http" {
  name          = "${var.project_name}-http-api"
  protocol_type = "HTTP"
  tags = {
    Project   = "StudyFlow"
    ManagedBy = "Terraform"
  }

  cors_configuration {
    allow_headers = ["authorization", "content-type"]
    allow_methods = ["GET", "POST", "PATCH", "DELETE", "OPTIONS"]
    allow_origins = [local.web_origin]
    max_age       = 3600
  }
}

resource "aws_apigatewayv2_authorizer" "entra" {
  api_id           = aws_apigatewayv2_api.http.id
  authorizer_type  = "JWT"
  name             = "entra-user-token"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [
      var.entra_api_client_id,
      var.entra_api_identifier_uri
    ]
    issuer = "https://login.microsoftonline.com/${var.azure_tenant_id}/v2.0"
  }
}

resource "aws_apigatewayv2_integration" "api" {
  api_id                 = aws_apigatewayv2_api.http.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.api.invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
}

locals {
  api_routes = {
    list_tasks     = "GET /tasks"
    create_task    = "POST /tasks"
    update_task    = "PATCH /tasks/{taskId}"
    delete_task    = "DELETE /tasks/{taskId}"
    request_upload = "POST /tasks/{taskId}/upload"
  }
}

resource "aws_apigatewayv2_route" "tasks" {
  for_each = local.api_routes

  api_id               = aws_apigatewayv2_api.http.id
  route_key            = each.value
  target               = "integrations/${aws_apigatewayv2_integration.api.id}"
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.entra.id
  authorization_scopes = ["access_as_user"]
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }
}

resource "aws_lambda_permission" "allow_api_gateway" {
  statement_id  = "AllowStudyFlowHttpApi"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http.execution_arn}/*/*"
}
