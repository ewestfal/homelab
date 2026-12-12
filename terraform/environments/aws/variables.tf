# Secrets are never variables here: AWS credentials come from the active AWS profile and the
# state encryption key from TF_ENCRYPTION (see versions.tf and scripts/tofu).

variable "account_id" {
  description = "The AWS account ID this configuration manages. Any other account is refused."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id must be the 12-digit AWS account ID."
  }
}

variable "region" {
  description = "AWS region. Alexa Smart Home skills for English (US) must use us-east-1."
  type        = string
  default     = "us-east-1"
}

variable "budget_limit_usd" {
  description = "Monthly cost budget in US dollars. Alerts only; nothing is stopped when it's exceeded."
  type        = number
  default     = 5

  validation {
    condition     = var.budget_limit_usd > 0
    error_message = "budget_limit_usd must be positive."
  }
}

variable "budget_alert_emails" {
  description = "Email addresses that receive the budget alerts."
  type        = list(string)

  validation {
    condition     = length(var.budget_alert_emails) > 0 && length(var.budget_alert_emails) <= 10
    error_message = "Give between 1 and 10 alert email addresses."
  }
}

variable "alexa_skill_id" {
  description = "ID of the Alexa Smart Home skill allowed to invoke the function (amzn1.ask.skill.…)."
  type        = string

  validation {
    condition     = startswith(var.alexa_skill_id, "amzn1.ask.skill.")
    error_message = "alexa_skill_id must start with amzn1.ask.skill."
  }
}

variable "home_assistant_url" {
  description = "Home Assistant's public HTTPS URL, without a trailing slash, e.g. https://ha.example.com."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+$", var.home_assistant_url))
    error_message = "home_assistant_url must be https://<host>[:port] with no path or trailing slash."
  }
}

variable "function_name" {
  description = "Name of the Lambda function (also names its role and log group)."
  type        = string
  default     = "alexa-smart-home"
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention for the function's log group."
  type        = number
  default     = 30
}
