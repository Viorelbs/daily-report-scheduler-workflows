output "workflow" {
  value = google_workflows_workflow.report.name
}

output "region" {
  value = var.region
}

output "bucket" {
  value = google_storage_bucket.reports.name
}

output "secret" {
  value = google_secret_manager_secret.email_api_key.secret_id
}
