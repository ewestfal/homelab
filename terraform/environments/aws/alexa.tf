# Alexa Smart Home skill backend: a Lambda function that forwards directives to Home Assistant
# (source: services/alexa-smart-home). It holds no credentials; Alexa passes the account-linking
# token with each directive. See docs/alexa-smart-home.md.

data "archive_file" "alexa" {
  type        = "zip"
  source_file = "${path.module}/../../../services/alexa-smart-home/lambda_function.py"
  output_path = "${path.module}/.build/${var.function_name}.zip"
}

resource "aws_cloudwatch_log_group" "alexa" {
  name              = "/aws/lambda/${var.function_name}"
  retention_in_days = var.log_retention_days
}

data "aws_iam_policy_document" "alexa_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "alexa" {
  name               = var.function_name
  description        = "Execution role for the ${var.function_name} Lambda function"
  assume_role_policy = data.aws_iam_policy_document.alexa_assume.json
}

# Least privilege: write to this function's own log group, nothing else. (Narrower than the
# AWS-managed AWSLambdaBasicExecutionRole, which allows any log group in the account.)
data "aws_iam_policy_document" "alexa_logs" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.alexa.arn}:*"]
  }
}

resource "aws_iam_role_policy" "alexa_logs" {
  name   = "write-own-logs"
  role   = aws_iam_role.alexa.id
  policy = data.aws_iam_policy_document.alexa_logs.json
}

resource "aws_lambda_function" "alexa" {
  function_name    = var.function_name
  description      = "Alexa Smart Home skill -> Home Assistant bridge"
  role             = aws_iam_role.alexa.arn
  runtime          = "python3.15"
  architectures    = ["arm64"]
  handler          = "lambda_function.lambda_handler"
  filename         = data.archive_file.alexa.output_path
  source_code_hash = data.archive_file.alexa.output_base64sha256

  # Amazon's guidance for smart home skills: at least 256 MB, timeout no more than 8 seconds.
  memory_size = 256
  timeout     = 8

  environment {
    variables = {
      BASE_URL           = var.home_assistant_url
      HA_TIMEOUT_SECONDS = "6"
    }
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.alexa.name
  }

  depends_on = [aws_iam_role_policy.alexa_logs]
}

# Only the one Alexa Smart Home skill may invoke the function.
resource "aws_lambda_permission" "alexa" {
  statement_id       = "AlexaSmartHomeSkill"
  action             = "lambda:InvokeFunction"
  function_name      = aws_lambda_function.alexa.function_name
  principal          = "alexa-connectedhome.amazon.com"
  event_source_token = var.alexa_skill_id
}
