variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "Region for Workflows and Cloud Scheduler"
  type        = string
  default     = "europe-west1"
}

variable "cron_schedule" {
  description = "Cron schedule (default: daily at 08:00)"
  type        = string
  default     = "0 8 * * *"
}

variable "sender_email" {
  description = "Sender address verified in Brevo"
  type        = string
}

variable "recipient_email" {
  description = "Address that receives the report"
  type        = string
}
