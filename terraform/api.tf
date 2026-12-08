# Orders API: HTTP API -> two Lambda functions -> DynamoDB.

resource "aws_dynamodb_table" "orders" {
  name             = "${var.project_name}-orders"
  billing_mode     = "PAY_PER_REQUEST"
  hash_key         = "order_id"
  stream_enabled   = true
  stream_view_type = "NEW_IMAGE"

  attribute {
    name = "order_id"
    type = "S"
  }

  attribute {
    name = "owner_sub"
    type = "S"
  }

  attribute {
    name = "created_at"
    type = "S"
  }

  global_secondary_index {
    name               = "orders-by-owner"
    projection_type    = "INCLUDE"
    non_key_attributes = ["status", "items", "failure_step"]

    key_schema {
      attribute_name = "owner_sub"
      key_type       = "HASH"
    }

    key_schema {
      attribute_name = "created_at"
      key_type       = "RANGE"
    }
  }

  point_in_time_recovery {
    enabled = true
  }
}

# --- API Gateway (HTTP API) ---

resource "aws_apigatewayv2_api" "orders" {
  name          = "${var.project_name}-api"
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins  = ["http://localhost:3000"]
    allow_methods  = ["GET", "POST", "OPTIONS"]
    allow_headers  = ["authorization", "content-type"]
    expose_headers = ["retry-after"]
    max_age        = 300
  }
}

resource "aws_apigatewayv2_authorizer" "orders" {
  api_id           = aws_apigatewayv2_api.orders.id
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]
  name             = "${var.project_name}-authorizer"

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.public.id]
    issuer   = "https://${aws_cognito_user_pool.public.endpoint}"
  }
}

resource "aws_apigatewayv2_integration" "create_order" {
  api_id                 = aws_apigatewayv2_api.orders.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.create_order.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_integration" "get_order" {
  api_id                 = aws_apigatewayv2_api.orders.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.get_order.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "create_order" {
  api_id               = aws_apigatewayv2_api.orders.id
  route_key            = "POST /orders"
  target               = "integrations/${aws_apigatewayv2_integration.create_order.id}"
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.orders.id
  authorization_scopes = ["aws.cognito.signin.user.admin"]

  depends_on = [aws_lambda_function.create_order, aws_lambda_function.get_order]
}

resource "aws_apigatewayv2_route" "get_order" {
  api_id               = aws_apigatewayv2_api.orders.id
  route_key            = "GET /orders/{order_id}"
  target               = "integrations/${aws_apigatewayv2_integration.get_order.id}"
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.orders.id
  authorization_scopes = ["aws.cognito.signin.user.admin"]

  depends_on = [aws_lambda_function.create_order, aws_lambda_function.get_order]
}

resource "aws_apigatewayv2_route" "list_orders" {
  api_id               = aws_apigatewayv2_api.orders.id
  route_key            = "GET /orders"
  target               = "integrations/${aws_apigatewayv2_integration.get_order.id}"
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.orders.id
  authorization_scopes = ["aws.cognito.signin.user.admin"]
}

# Stage-wide throttling is best effort, not a per-user limit or cost cap.
resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.orders.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }
}

resource "aws_lambda_permission" "create_order" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.create_order.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.orders.execution_arn}/*/*"
}

resource "aws_lambda_permission" "get_order" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.get_order.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.orders.execution_arn}/*/*"
}
