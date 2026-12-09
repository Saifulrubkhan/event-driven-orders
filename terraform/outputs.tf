output "api_url" {
  description = "Base URL of the orders API."
  value       = aws_apigatewayv2_api.orders.api_endpoint
}

output "public_cognito_user_pool_id" {
  description = "User pool for public registration."
  value       = aws_cognito_user_pool.public.id
}

output "public_cognito_client_id" {
  description = "App client for the public API."
  value       = aws_cognito_user_pool_client.public.id
}

output "public_cognito_issuer" {
  description = "Cognito issuer URL for the frontend."
  value       = "https://${aws_cognito_user_pool.public.endpoint}"
}

output "public_cognito_domain" {
  description = "Managed login domain."
  value       = "https://${aws_cognito_user_pool_domain.public.domain}.auth.${var.region}.amazoncognito.com"
}

output "orders_table" {
  description = "DynamoDB table that stores orders."
  value       = aws_dynamodb_table.orders.name
}

output "processing_workflow" {
  description = "Step Functions state machine started by a new order."
  value       = aws_sfn_state_machine.orders.name
}
