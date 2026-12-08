resource "aws_cloudwatch_log_group" "publish_order" {
  name              = "/aws/lambda/${var.project_name}-publish-order"
  retention_in_days = 14
}

data "archive_file" "publish_order" {
  type        = "zip"
  source_dir  = "${path.module}/../src/publish_order"
  output_path = "${path.module}/../build/publish_order.zip"
}

resource "aws_iam_role" "publish_order" {
  name               = "${var.project_name}-publish-order"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "publish_order_logs" {
  role       = aws_iam_role.publish_order.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "publish_order" {
  name = "read-stream-and-publish"
  role = aws_iam_role.publish_order.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:DescribeStream", "dynamodb:GetRecords", "dynamodb:GetShardIterator"]
        Resource = aws_dynamodb_table.orders.stream_arn
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:ListStreams"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = aws_cloudwatch_event_bus.orders.arn
      },
      {
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = aws_sqs_queue.delivery_failures.arn
      }
    ]
  })
}

resource "aws_lambda_function" "publish_order" {
  function_name    = "${var.project_name}-publish-order"
  role             = aws_iam_role.publish_order.arn
  runtime          = "python3.13"
  handler          = "handler.handler"
  filename         = data.archive_file.publish_order.output_path
  source_code_hash = data.archive_file.publish_order.output_base64sha256
  timeout          = 30

  environment {
    variables = {
      EVENT_BUS = aws_cloudwatch_event_bus.orders.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.publish_order, aws_iam_role_policy.publish_order]
}

resource "aws_lambda_event_source_mapping" "orders_stream" {
  event_source_arn               = aws_dynamodb_table.orders.stream_arn
  function_name                  = aws_lambda_function.publish_order.arn
  starting_position              = "TRIM_HORIZON"
  batch_size                     = 10
  maximum_retry_attempts         = 5
  maximum_record_age_in_seconds  = 3600
  bisect_batch_on_function_error = true

  filter_criteria {
    filter {
      pattern = jsonencode({ eventName = ["INSERT"] })
    }
  }

  destination_config {
    on_failure {
      destination_arn = aws_sqs_queue.delivery_failures.arn
    }
  }

  depends_on = [aws_cloudwatch_event_target.workflow]
}

resource "aws_cloudwatch_event_bus" "orders" {
  name = "${var.project_name}-events"
}

resource "aws_cloudwatch_event_rule" "order_placed" {
  name           = "${var.project_name}-order-placed"
  event_bus_name = aws_cloudwatch_event_bus.orders.name
  event_pattern = jsonencode({
    source      = ["orders"]
    detail-type = ["OrderPlaced"]
  })
}

resource "aws_sqs_queue" "delivery_failures" {
  name                      = "${var.project_name}-processing-delivery-failures"
  message_retention_seconds = 1209600
}

data "aws_iam_policy_document" "delivery_failures" {
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.delivery_failures.arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.order_placed.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "delivery_failures" {
  queue_url = aws_sqs_queue.delivery_failures.id
  policy    = data.aws_iam_policy_document.delivery_failures.json
}

data "aws_iam_policy_document" "states_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "workflow" {
  name               = "${var.project_name}-workflow"
  assume_role_policy = data.aws_iam_policy_document.states_assume.json
}

resource "aws_iam_role_policy" "workflow" {
  name = "update-orders"
  role = aws_iam_role.workflow.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["dynamodb:UpdateItem", "dynamodb:GetItem"]
      Resource = aws_dynamodb_table.orders.arn
    }]
  })
}

resource "aws_sfn_state_machine" "orders" {
  name     = "${var.project_name}-processing"
  role_arn = aws_iam_role.workflow.arn
  type     = "STANDARD"
  definition = templatefile("${path.module}/order-workflow.asl.json.tftpl", {
    table_name = aws_dynamodb_table.orders.name
  })
  depends_on = [aws_iam_role_policy.workflow]
}

data "aws_iam_policy_document" "events_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "events_workflow" {
  name               = "${var.project_name}-events-workflow"
  assume_role_policy = data.aws_iam_policy_document.events_assume.json
}

resource "aws_iam_role_policy" "events_workflow" {
  name = "start-workflow"
  role = aws_iam_role.events_workflow.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["states:StartExecution"]
      Resource = aws_sfn_state_machine.orders.arn
    }]
  })
}

resource "aws_cloudwatch_event_target" "workflow" {
  rule           = aws_cloudwatch_event_rule.order_placed.name
  event_bus_name = aws_cloudwatch_event_bus.orders.name
  arn            = aws_sfn_state_machine.orders.arn
  role_arn       = aws_iam_role.events_workflow.arn
  input_path     = "$.detail"

  dead_letter_config {
    arn = aws_sqs_queue.delivery_failures.arn
  }

  retry_policy {
    maximum_event_age_in_seconds = 3600
    maximum_retry_attempts       = 12
  }

  depends_on = [aws_iam_role_policy.events_workflow, aws_sqs_queue_policy.delivery_failures]
}

resource "aws_cloudwatch_metric_alarm" "delivery_failures" {
  alarm_name          = "${var.project_name}-processing-delivery-failures"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = 300
  statistic           = "Maximum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  dimensions = {
    QueueName = aws_sqs_queue.delivery_failures.name
  }
}

resource "aws_cloudwatch_metric_alarm" "workflow_failed" {
  alarm_name          = "${var.project_name}-processing-workflow-failed"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ExecutionsFailed"
  namespace           = "AWS/States"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  dimensions = {
    StateMachineArn = aws_sfn_state_machine.orders.arn
  }
}

resource "aws_cloudwatch_metric_alarm" "workflow_timed_out" {
  alarm_name          = "${var.project_name}-processing-workflow-timed-out"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ExecutionsTimedOut"
  namespace           = "AWS/States"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  dimensions = {
    StateMachineArn = aws_sfn_state_machine.orders.arn
  }
}
