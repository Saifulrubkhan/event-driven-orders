output "budget_name" {
  description = "Find it in the console under Billing, Budgets."
  value       = aws_budgets_budget.monthly.name
}
