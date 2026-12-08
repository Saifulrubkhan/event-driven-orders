variable "region" {
  description = "AWS region for every resource in this project."
  type        = string
  default     = "ca-central-1"
}

variable "project_name" {
  description = "Used in resource names and the Project tag."
  type        = string
  default     = "event-driven-orders"
}

variable "alert_email" {
  description = "Where budget and alarm emails go. Set it in terraform.tfvars, never commit it."
  type        = string
}

variable "monthly_budget_usd" {
  description = "Monthly spend limit for the whole AWS account, in USD."
  type        = number
  default     = 20
}
