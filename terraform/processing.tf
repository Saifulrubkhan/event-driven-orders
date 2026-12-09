# A new order row starts this path: DynamoDB stream -> EventBridge Pipe ->
# event bus -> Step Functions. The pipe replaces a publisher Lambda.

resource "aws_iam_role" "pipe" {
  name = "${var.project_name}-order-pipe"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "pipes.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "pipe" {
  name = "read-stream-and-publish"
  role = aws_iam_role.pipe.id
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

resource "aws_cloudwatch_event_bus" "orders" {
  name = "${var.project_name}-events"
}

resource "aws_sqs_queue" "delivery_failures" {
  name                      = "${var.project_name}-processing-delivery-failures"
  message_retention_seconds = 1209600
}

resource "aws_pipes_pipe" "order_placed" {
  name     = "${var.project_name}-order-placed"
  role_arn = aws_iam_role.pipe.arn
  source   = aws_dynamodb_table.orders.stream_arn
  target   = aws_cloudwatch_event_bus.orders.arn

  source_parameters {
    dynamodb_stream_parameters {
      starting_position                  = "TRIM_HORIZON"
      batch_size                         = 10
      maximum_retry_attempts             = 5
      maximum_record_age_in_seconds      = 3600
      on_partial_batch_item_failure      = "AUTOMATIC_BISECT"
      maximum_batching_window_in_seconds = 0

      dead_letter_config {
        arn = aws_sqs_queue.delivery_failures.arn
      }
    }

    filter_criteria {
      filter {
        pattern = jsonencode({ eventName = ["INSERT"] })
      }
    }
  }

  target_parameters {
    input_template = "{\"order_id\": \"<$.dynamodb.NewImage.order_id.S>\", \"failure_step\": \"<$.dynamodb.NewImage.simulate_failure.S>\"}"

    eventbridge_event_bus_parameters {
      source      = "orders"
      detail_type = "OrderPlaced"
    }
  }

  depends_on = [aws_iam_role_policy.pipe, aws_cloudwatch_event_target.workflow]
}

resource "aws_cloudwatch_event_rule" "order_placed" {
  name           = "${var.project_name}-order-placed"
  event_bus_name = aws_cloudwatch_event_bus.orders.name
  event_pattern = jsonencode({
    source      = ["orders"]
    detail-type = ["OrderPlaced"]
  })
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

resource "aws_iam_role" "workflow" {
  name = "${var.project_name}-workflow"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "states.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "workflow" {
  name = "update-orders"
  role = aws_iam_role.workflow.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["dynamodb:UpdateItem"]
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

resource "aws_iam_role" "events_workflow" {
  name = "${var.project_name}-events-workflow"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "events.amazonaws.com" }
    }]
  })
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

  depends_on = [aws_iam_role_policy.events_workflow, aws_sqs_queue_policy.delivery_failures]
}
