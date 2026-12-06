output "api_base_url" {
  description = "HTTPS endpoint for the authenticated AWS HTTP API."
  value       = "${aws_apigatewayv2_api.http.api_endpoint}/"
}

output "aws_upload_bucket_name" {
  value       = aws_s3_bucket.uploads.bucket
  description = "Private S3 bucket receiving signed browser uploads."
}

output "dynamodb_table_name" {
  value       = aws_dynamodb_table.tasks.name
  description = "On-demand table holding per-user tasks and uploaded note metadata."
}
