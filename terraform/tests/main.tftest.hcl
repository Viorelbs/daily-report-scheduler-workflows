# Run with "terraform test". The provider is mocked, so no GCP account is needed.
mock_provider "google" {}

variables {
  project_id      = "test-project"
  sender_email    = "sender@example.com"
  recipient_email = "recipient@example.com"
}

run "daily_schedule" {
  command = plan

  assert {
    condition     = google_cloud_scheduler_job.daily.schedule == "0 8 * * *"
    error_message = "The report must run daily at 08:00."
  }

  assert {
    condition     = google_cloud_scheduler_job.daily.time_zone == "Europe/Bucharest"
    error_message = "The time zone must be Romanian time."
  }

  assert {
    condition     = endswith(google_cloud_scheduler_job.daily.http_target[0].uri, "/workflows/raport-zilnic/executions")
    error_message = "The scheduler must start the report workflow."
  }
}

run "private_bucket" {
  command = plan

  assert {
    condition     = google_storage_bucket.reports.public_access_prevention == "enforced"
    error_message = "The bucket must never become public."
  }
}

run "same_data_location" {
  command = plan

  assert {
    condition     = google_bigquery_dataset.report.location == "US" && google_storage_bucket.reports.location == "US"
    error_message = "The dataset and bucket must be in the US, like the public dataset."
  }
}

run "workflow_yaml" {
  command = plan

  assert {
    condition = alltrue([
      for name in ["main", "run_query", "export_report", "send_email", "compensate", "finalize"] :
      contains(keys(yamldecode(google_workflows_workflow.report.source_contents)), name)
    ])
    error_message = "workflow.yaml is missing a component from the diagram."
  }

  # Every variable read with sys.get_env() must be set by Terraform
  assert {
    condition = alltrue([
      for v in flatten(regexall("sys\\.get_env\\(\"([A-Z_]+)\"\\)", google_workflows_workflow.report.source_contents)) :
      startswith(v, "GOOGLE_CLOUD_") || contains(keys(google_workflows_workflow.report.user_env_vars), v)
    ])
    error_message = "The workflow reads a variable that main.tf does not define."
  }

  # Workflows limit: 400 characters per expression
  assert {
    condition = alltrue([
      for x in regexall("\\$\\{[^}]*\\}", google_workflows_workflow.report.source_contents) : length(x) <= 400
    ])
    error_message = "An expression is longer than 400 characters."
  }
}
