output "budget" {
  description = "Monthly budget name and limit."
  value       = "${aws_budgets_budget.monthly.name}: ${aws_budgets_budget.monthly.limit_amount} ${aws_budgets_budget.monthly.limit_unit}/month"
}

output "alexa_lambda_arn" {
  description = "Paste into the skill's Smart Home > Default endpoint."
  value       = aws_lambda_function.alexa.arn
}
