output "api_url" {
  description = "Base URL of the orders API."
  value       = aws_apigatewayv2_api.orders.api_endpoint
}

output "orders_table" {
  value = aws_dynamodb_table.orders.name
}

output "processing_workflow" {
  description = "Step Functions state machine for simulated order processing."
  value       = aws_sfn_state_machine.orders.name
}

output "processing_delivery_failures_queue" {
  description = "Queue containing failed stream and EventBridge deliveries."
  value       = aws_sqs_queue.delivery_failures.name
}

output "cognito_user_pool_id" {
  description = "Original administrator-managed user pool; not used by the API authorizer."
  value       = aws_cognito_user_pool.orders.id
}

output "cognito_client_id" {
  description = "Original administrator-managed user pool client."
  value       = aws_cognito_user_pool_client.orders.id
}

output "public_cognito_user_pool_id" {
  description = "User pool for public registration."
  value       = aws_cognito_user_pool.public.id
}

output "public_cognito_client_id" {
  description = "App client for the public API."
  value       = aws_cognito_user_pool_client.public.id
}

output "public_cognito_domain" {
  description = "Managed login domain."
  value       = "https://${aws_cognito_user_pool_domain.public.domain}.auth.${var.region}.amazoncognito.com"
}

output "budget_name" {
  description = "Find it in the console under Billing, Budgets."
  value       = aws_budgets_budget.monthly.name
}
