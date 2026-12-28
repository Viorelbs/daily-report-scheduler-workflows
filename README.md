# Daily report with Cloud Scheduler and Workflows

University project (topic FCC_57, Cloud Computing Fundamentals). Every day at 08:00
(Europe/Bucharest), Cloud Scheduler starts a workflow that:

1. runs `report.sql` in BigQuery and stores the result in a temporary table;
2. exports the table as a CSV file to a private Cloud Storage bucket;
3. sends the CSV by e-mail (Brevo);
4. deletes the temporary table.

| Error | Behaviour |
|---|---|
| Transient, during query or export | up to 3 retries, waiting 2, 4 and 8 seconds |
| Permanent, before the e-mail | deletes the table and the incomplete CSV |
| While sending the e-mail | deletes the table, keeps the CSV |

## Files

| Path | Purpose |
|---|---|
| `workflow.yaml` | orchestration, retries and compensation |
| `report.sql` | report query |
| `terraform/` | all GCP resources and the tests |
| `.github/workflows/ci.yml` | lint, format, validate, test |

## Prerequisites

- Terraform and the gcloud CLI;
- a GCP project with billing enabled;
- a Brevo account with a verified sender and an API key;
- if Brevo returns 401 with a message about the IP address, turn off blocking of
  unknown IPs for API keys (Workflows has no fixed IP).

```bash
gcloud auth login
gcloud config set project PROJECT_ID
gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com
gcloud auth application-default login
gcloud auth application-default set-quota-project PROJECT_ID
```

## Deploy

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # fill in the values
terraform init
terraform apply

# API key: typed hidden, so it stays out of the shell history
read -rs KEY; printf '%s' "$KEY" | gcloud secrets versions add brevo-api-key --data-file=-; unset KEY
```

The first `apply` may fail with "Workflows service agent does not exist" because the
API was just enabled. Wait a minute and run it again.

## Run and demo

Run these from `terraform/`. The deployed resources have Romanian names
(`raport-zilnic` means "daily report").

```bash
# Normal run
gcloud workflows run raport-zilnic --location=europe-west1

# Start it through Cloud Scheduler, without waiting for 08:00
gcloud scheduler jobs run raport-zilnic --location=europe-west1

# Export error: 4 attempts in the logs, then compensation
gcloud workflows run raport-zilnic --location=europe-west1 --data='{"simulate_error":"export"}'

# E-mail error: the CSV stays in the bucket
gcloud workflows run raport-zilnic --location=europe-west1 --data='{"simulate_error":"email"}'

# Results
gcloud storage ls "gs://$(terraform output -raw bucket)"
gcloud logging read 'resource.type="workflows.googleapis.com/Workflow"' --limit=20 --freshness=1h
```

A successful execution returns the row count and the duration of each step.

## Tests

```bash
cd terraform
terraform init -backend=false
terraform fmt -check -recursive && terraform validate && terraform test
```

The tests use a mocked provider: they check the configuration, not a real cloud run.

## Clean up

```bash
cd terraform && terraform destroy
```
