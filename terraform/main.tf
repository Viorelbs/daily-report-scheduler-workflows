terraform {
  required_version = ">= 1.7"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

locals {
  # The public dataset is in the US and BigQuery needs the result table
  # in the same location. The bucket is there too, for the export.
  data_location = "US"
}

# ---------- APIs ----------
resource "google_project_service" "api" {
  for_each = toset([
    "bigquery.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "cloudscheduler.googleapis.com",
    "iam.googleapis.com",
    "secretmanager.googleapis.com",
    "storage.googleapis.com",
    "workflowexecutions.googleapis.com",
    "workflows.googleapis.com",
  ])

  service            = each.value
  disable_on_destroy = false
}

# ---------- Data ----------
resource "google_bigquery_dataset" "report" {
  dataset_id                  = "raport_zilnic"
  location                    = local.data_location
  default_table_expiration_ms = 24 * 60 * 60 * 1000 # safety net: 24 h
  delete_contents_on_destroy  = true

  depends_on = [google_project_service.api]
}

resource "google_storage_bucket" "reports" {
  name                        = "${var.project_id}-rapoarte"
  location                    = local.data_location
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  lifecycle_rule {
    condition {
      age = 30
    }
    action {
      type = "Delete"
    }
  }

  depends_on = [google_project_service.api]
}

# Empty secret. The value is added with gcloud so it never reaches the Terraform state.
resource "google_secret_manager_secret" "email_api_key" {
  secret_id = "brevo-api-key"

  replication {
    auto {}
  }

  depends_on = [google_project_service.api]
}

# ---------- Service accounts and least privilege ----------
resource "google_service_account" "workflow" {
  account_id   = "raport-workflow"
  display_name = "Runs the report workflow"

  depends_on = [google_project_service.api]
}

resource "google_service_account" "scheduler" {
  account_id   = "raport-scheduler"
  display_name = "Starts the report workflow"

  depends_on = [google_project_service.api]
}

# Can run BigQuery jobs and write logs in the project
resource "google_project_iam_member" "workflow" {
  for_each = toset(["roles/bigquery.jobUser", "roles/logging.logWriter"])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.workflow.email}"
}

# Can edit tables only in this dataset
resource "google_bigquery_dataset_iam_member" "workflow" {
  dataset_id = google_bigquery_dataset.report.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.workflow.email}"
}

# Can manage files only in this bucket
resource "google_storage_bucket_iam_member" "workflow" {
  bucket = google_storage_bucket.reports.name
  role   = "roles/storage.objectUser"
  member = "serviceAccount:${google_service_account.workflow.email}"
}

# Can read only this secret
resource "google_secret_manager_secret_iam_member" "workflow" {
  secret_id = google_secret_manager_secret.email_api_key.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.workflow.email}"
}

# The scheduler can only start workflows
resource "google_project_iam_member" "scheduler" {
  project = var.project_id
  role    = "roles/workflows.invoker"
  member  = "serviceAccount:${google_service_account.scheduler.email}"
}

# ---------- Workflow ----------
resource "google_workflows_workflow" "report" {
  name                = "raport-zilnic"
  region              = var.region
  service_account     = google_service_account.workflow.id
  source_contents     = file("${path.module}/../workflow.yaml")
  deletion_protection = false # allows terraform destroy

  # Read in the YAML with sys.get_env()
  user_env_vars = {
    REPORT_SQL      = file("${path.module}/../report.sql")
    DATASET         = google_bigquery_dataset.report.dataset_id
    BUCKET          = google_storage_bucket.reports.name
    SECRET_ID       = google_secret_manager_secret.email_api_key.secret_id
    SENDER_EMAIL    = var.sender_email
    RECIPIENT_EMAIL = var.recipient_email
  }

  depends_on = [google_project_service.api]
}

# ---------- Daily schedule ----------
resource "google_cloud_scheduler_job" "daily" {
  name      = "raport-zilnic"
  region    = var.region
  schedule  = var.cron_schedule
  time_zone = "Europe/Bucharest"

  http_target {
    http_method = "POST"
    uri         = "https://workflowexecutions.googleapis.com/v1/projects/${var.project_id}/locations/${var.region}/workflows/${google_workflows_workflow.report.name}/executions"
    headers     = { "Content-Type" = "application/json" }
    body        = base64encode("{}")

    # OAuth, not OIDC, because the target is a Google API
    oauth_token {
      service_account_email = google_service_account.scheduler.email
    }
  }

  depends_on = [google_project_service.api]
}
