# AWS Lambda functions deploy main.tf

# Configure the AWS provider
provider "aws" {
  version = "~> 6.0"
  region = "us-east-1" # Specify your desired AWS region
  access_key = "my-access-key"
  secret_key = "my-secret-key"
}

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

# Define the IAM exec Role for Lambda
resource "aws_iam_role" "lambda_exec_role" {
  name = "lambda_exec_role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Action = "sts:AssumeRole",
        Effect = "Allow",
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

# Package adder function
data "archive_file" "lambda_adder_zip" {
  type        = "zip"
  source_file = "Lambda Functions/adder.py"
  output_path = "lambda_adder.zip"
}

# Package whoami function
data "archive_file" "lambda_whoami_zip" {
  type        = "zip"
  source_file = "Lambda Functions/aws_whoami.py"
  output_path = "lambda_whoami.zip"
}

# Setup AWS resource for an adder Lambda function
resource "aws_lambda_function" "aws_adder" {
  function_name    = "aws_adder"
  handler          = "adder.lambda_handler"
  runtime          = "python3.12" # Or your preferred Python runtime
  role             = aws_iam_role.lambda_exec_role.arn
  filename         = data.archive_file.lambda_adder_zip.output_path
  source_code_hash = data.archive_file.lambda_adder_zip.output_base64sha256
}

# Setup AWS resource for whoami Lambda function
resource "aws_lambda_function" "aws_whoami" {
  function_name    = "aws_whoami"
  handler          = "aws_whoami.lambda_handler"
  runtime          = "python3.12" # Or your preferred Python runtime
  role             = aws_iam_role.lambda_exec_role.arn
  filename         = data.archive_file.lambda_whoami_zip.output_path
  source_code_hash = data.archive_file.lambda_whoami_zip.output_base64sha256
}

# Setup API Gateway for adder endpoint
resource "aws_api_gateway_rest_api" "adder_api" {
  name        = "adderAPI"
  description = "API Gateway for adder Lambda"
}

# Setup API Gateway for whoami endpoint
resource "aws_api_gateway_rest_api" "whoami_api" {
  name        = "whoamiAPI"
  description = "API Gateway for whoami Lambda"
}


# adder API Gateway Resource (/adder)
resource "aws_api_gateway_resource" "adder_resource" {
  rest_api_id = aws_api_gateway_rest_api.adder_api.id
  parent_id   = aws_api_gateway_rest_api.adder_api.root_resource_id
  path_part   = "adder"
}

# API Gateway Method (GET)
resource "aws_api_gateway_method" "get_hello_method" {
  rest_api_id   = aws_api_gateway_rest_api.adder_api.id
  resource_id   = aws_api_gateway_resource.adder_resource.id
  http_method   = "GET"
  authorization = "NONE"
}

# API Gateway Integration for adder Lambda function
resource "aws_api_gateway_integration" "lambda_integration" {
  rest_api_id             = aws_api_gateway_rest_api.adder_api.id
  resource_id             = aws_api_gateway_resource.adder_resource.id
  http_method             = aws_api_gateway_method.get_hello_method.http_method
  integration_http_method = "POST" # Lambda integrations use POST
  type                    = "AWS_PROXY" # Use AWS_PROXY for simpler integration
  uri                     = aws_lambda_function.aws_adder.invoke_arn
}

# Lambda Permission for API Gateway to invoke adder
resource "aws_lambda_permission" "allow_api_gateway" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = "aws_adder"
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.adder_api.execution_arn}/*/*"
}

# adderAPI Gateway Deployment
resource "aws_api_gateway_deployment" "adder_deployment" {
  rest_api_id = aws_api_gateway_rest_api.adder_api.id
  # Force new deployment on changes to method or integration
  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_method.get_hello_method.id,
      aws_api_gateway_integration.lambda_integration.id,
    ]))
  }
  lifecycle {
    create_before_destroy = true
  }
}

# 11. API Gateway Stage
resource "aws_api_gateway_stage" "dev_stage" {
  deployment_id = aws_api_gateway_deployment.adder_deployment.id
  rest_api_id   = aws_api_gateway_rest_api.adder_api.id
  stage_name    = "dev"
}

# Output the API Gateway endpoint URL
output "api_gateway_url" {
  value = aws_api_gateway_stage.dev_stage.invoke_url
}