resource "aws_cognito_user_pool" "orders" {
  name = "${var.project_name}-users"

  admin_create_user_config {
    allow_admin_create_user_only = true
  }
}

resource "aws_cognito_user_pool_client" "orders" {
  name         = "${var.project_name}-client"
  user_pool_id = aws_cognito_user_pool.orders.id

  explicit_auth_flows           = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  prevent_user_existence_errors = "ENABLED"
}

resource "aws_cognito_user_pool" "public" {
  name                     = "${var.project_name}-public-users"
  user_pool_tier           = "ESSENTIALS"
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]
  mfa_configuration        = "OPTIONAL"

  schema {
    name                = "email"
    attribute_data_type = "String"
    required            = true
    mutable             = true
    string_attribute_constraints {
      min_length = 0
      max_length = 2048
    }
  }

  admin_create_user_config {
    allow_admin_create_user_only = false
  }

  software_token_mfa_configuration {
    enabled = true
  }

  user_attribute_update_settings {
    attributes_require_verification_before_update = ["email"]
  }
}

resource "aws_cognito_user_pool_client" "public" {
  name                                 = "${var.project_name}-public-client"
  user_pool_id                         = aws_cognito_user_pool.public.id
  generate_secret                      = false
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "aws.cognito.signin.user.admin"]
  callback_urls                        = ["http://localhost:3000/callback"]
  supported_identity_providers         = ["COGNITO"]
  explicit_auth_flows                  = ["ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  prevent_user_existence_errors        = "ENABLED"
}

resource "aws_cognito_user_pool_domain" "public" {
  domain                = "order-status"
  user_pool_id          = aws_cognito_user_pool.public.id
  managed_login_version = 2
}

resource "aws_cognito_managed_login_branding" "public" {
  user_pool_id                = aws_cognito_user_pool.public.id
  client_id                   = aws_cognito_user_pool_client.public.id
  use_cognito_provided_values = true
}
