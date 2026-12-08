# --- Lambda packaging ---

data "archive_file" "create_order" {
  type        = "zip"
  source_file = "${path.module}/../src/create_order/handler.py"
  output_path = "${path.module}/../build/create_order.zip"
}

data "archive_file" "get_order" {
  type        = "zip"
  source_file = "${path.module}/../src/get_order/handler.py"
  output_path = "${path.module}/../build/get_order.zip"
}

# --- IAM: one role per function, least privilege ---

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "create_order" {
  name               = "${var.project_name}-create-order"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role" "get_order" {
  name               = "${var.project_name}-get-order"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "create_order_logs" {
  role       = aws_iam_role.create_order.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "get_order_logs" {
  role       = aws_iam_role.get_order.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "create_order_db" {
  name = "orders-table-write"
  role = aws_iam_role.create_order.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["dynamodb:PutItem"]
      Resource = aws_dynamodb_table.orders.arn
    }]
  })
}

resource "aws_iam_role_policy" "get_order_db" {
  name = "orders-table-read"
  role = aws_iam_role.get_order.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem"]
        Resource = aws_dynamodb_table.orders.arn
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:Query"]
        Resource = "${aws_dynamodb_table.orders.arn}/index/orders-by-owner"
      }
    ]
  })
}

# --- Lambda functions ---

resource "aws_cloudwatch_log_group" "create_order" {
  name              = "/aws/lambda/${var.project_name}-create-order"
  retention_in_days = 14
}

resource "aws_cloudwatch_log_group" "get_order" {
  name              = "/aws/lambda/${var.project_name}-get-order"
  retention_in_days = 14
}

resource "aws_lambda_function" "create_order" {
  function_name    = "${var.project_name}-create-order"
  role             = aws_iam_role.create_order.arn
  runtime          = "python3.13"
  handler          = "handler.handler"
  filename         = data.archive_file.create_order.output_path
  source_code_hash = data.archive_file.create_order.output_base64sha256
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      ORDERS_TABLE = aws_dynamodb_table.orders.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.create_order, aws_iam_role_policy.create_order_db]
}

resource "aws_lambda_function" "get_order" {
  function_name    = "${var.project_name}-get-order"
  role             = aws_iam_role.get_order.arn
  runtime          = "python3.13"
  handler          = "handler.handler"
  filename         = data.archive_file.get_order.output_path
  source_code_hash = data.archive_file.get_order.output_base64sha256
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      ORDERS_TABLE = aws_dynamodb_table.orders.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.get_order, aws_iam_role_policy.get_order_db]
}
