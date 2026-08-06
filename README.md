# Food delivery: production GCP data pipeline

This reference project ingests order-event JSON into Cloud Storage, orchestrates validation and loads with Cloud Composer 3 (Airflow), and stores curated orders in BigQuery. Terraform owns cloud infrastructure; GitHub Actions runs plan/apply using keyless Workload Identity Federation (WIF).

## Architecture

`Order API / POS -> gs://raw -> Composer DAG -> gs://processed or rejected -> BigQuery analytics.orders`

Terraform state is kept separately in a versioned, encrypted GCS bucket. `bootstrap/` creates this bucket and the CI identity once. `infra/` is the application stack and uses that bucket as its backend.

## Before you begin

1. Create or select a billing-enabled GCP project. Install and authenticate the [gcloud CLI](https://cloud.google.com/sdk/docs/install), Terraform >= 1.6, and Git.
2. Set your project and acquire local Application Default Credentials:

```powershell
gcloud auth login
gcloud auth application-default login
gcloud config set project YOUR_PROJECT_ID
```

3. Copy the two example variable files, replace every `CHANGE_ME` value, and never commit the resulting `.tfvars` files.

```powershell
Copy-Item bootstrap\terraform.tfvars.example bootstrap\terraform.tfvars
Copy-Item infra\terraform.tfvars.example infra\terraform.tfvars
```

Choose a globally unique `state_bucket_name` and keep the Composer image version pinned. Composer creation typically takes about 25 minutes and incurs meaningful cost; use `environment=dev` first.

## Step 1 — Bootstrap remote state and GitHub deployment identity

```powershell
Set-Location bootstrap
terraform init
terraform fmt -check
terraform validate
terraform plan -out bootstrap.tfplan
terraform show bootstrap.tfplan
terraform apply bootstrap.tfplan
terraform output
```

Copy outputs `workload_identity_provider` and `terraform_service_account`. Add them to the GitHub repository as Actions **variables** named `GCP_WIF_PROVIDER` and `GCP_TERRAFORM_SA`.

Also add `GCP_PROJECT_ID`, `TF_STATE_BUCKET`, and `COMPOSER_IMAGE_VERSION` as repository/environment variables. The workflow creates ephemeral backend and Terraform input files from these values; neither is committed.

The provider trusts only the declared GitHub repository; change `github_repository` before applying. In production, make a second CI service account/provider that only trusts the protected `main` branch or GitHub environment.

## Step 2 — Deploy development infrastructure

Edit `infra/backend.hcl` with the bootstrap bucket, then:

```powershell
Set-Location ..\infra
terraform init -backend-config=backend.hcl
terraform fmt -recursive -check
terraform validate
terraform plan -var-file=terraform.tfvars -out dev.tfplan
terraform show dev.tfplan
terraform apply dev.tfplan
terraform output
```

The first apply enables required APIs, creates the raw/processed/rejected buckets, BigQuery dataset/table, least-privilege Composer worker account, and Composer 3. Update an existing bucket by changing only its declared Terraform argument (for example `lifecycle_rule`), then run plan/apply. Terraform will show whether the change is in-place or a replacement.

## Bucket CRUD, the Terraform-safe meaning

Terraform manages desired state, rather than application data objects. The three buckets are created by `google_storage_bucket`; changes are reviewed through `plan`; destruction is protected with `prevent_destroy` in production.

```powershell
# Create: apply the resource declaration
terraform apply -var-file=terraform.tfvars

# Read: compare GCP against Terraform and refresh state
terraform plan -refresh-only -var-file=terraform.tfvars
terraform state show 'google_storage_bucket.raw'

# Update: edit the .tf declaration, then preview and apply
terraform plan -var-file=terraform.tfvars
terraform apply -var-file=terraform.tfvars

# Delete only a non-production resource after removing prevent_destroy.
# First target a review plan; do not use -auto-approve for destruction.
terraform plan -destroy -target=google_storage_bucket.raw -var-file=terraform.tfvars
```

To let the running service write orders, grant its service account `roles/storage.objectCreator` on the raw bucket. Do not let the API use Terraform credentials.

## Step 3 — Deploy the DAG and test a real event

Composer owns the DAG bucket, so deploy DAG code with `gcloud storage`, not a Terraform bucket-object resource:

```powershell
$dagBucket = terraform output -raw composer_dag_bucket
gcloud storage cp ..\dags\order_events_pipeline.py "${dagBucket}/order_events_pipeline.py"

# Upload a test event through the application identity in a real integration.
gcloud storage cp ..\sample-data\order-001.json "$(terraform output -raw raw_bucket)/orders/order-001.json"
```

In the Airflow UI, run `food_delivery_order_events`. Verify the BigQuery table and the processed/rejected bucket. The included DAG is deliberately simple; production code should use a schema registry, deduplication key, dead-letter alerting, and integration tests.

## CI/CD and Git flow

```powershell
Set-Location ..
git init
git add .
git commit -m "feat: bootstrap food delivery data platform"
git branch -M main
git remote add origin https://github.com/YOUR_GITHUB_USERNAME/food-delivery-platform.git
git push -u origin main
```

Create GitHub environments `dev` and `prod`; require reviewers for `prod`. A pull request runs formatting, validation and a saved plan. A push to `main` applies **dev**. Production deployment should be a manually approved workflow/environment using `infra/environments/prod.tfvars` and an isolated state prefix or project. Use tags such as `v1.3.0` for releases.

The workflow authenticates through OIDC/WIF, so it has no long-lived JSON service-account key. Give the CI account only the roles defined in `bootstrap/main.tf`, and ideally narrow them further with per-project custom roles.

## Routine and incident commands

```powershell
terraform init -upgrade                         # deliberately review provider/module changes
terraform providers lock -platform=windows_amd64 -platform=linux_amd64
terraform state list
terraform plan -refresh-only -var-file=terraform.tfvars  # drift detection
terraform apply -refresh-only -var-file=terraform.tfvars # accept intentional drift only after review
terraform import google_storage_bucket.raw projects/PROJECT/buckets/BUCKET
terraform destroy -var-file=terraform.tfvars              # dev teardown only; approval required
```

Avoid `terraform apply -auto-approve`, `-target` (except break-glass recovery), and manual cloud-console changes. State locking prevents concurrent applies. Back up and test restores of state; GCS object versioning retains prior state versions.

## Production hardening checklist

- Separate dev/stage/prod projects and state prefixes; do not share Composer or datasets.
- Use CMEK, VPC Service Controls, private Composer, Cloud NAT, Secret Manager, budgets/alerts, and organization policies when required.
- Enforce branch protection, CODEOWNERS, required `plan` checks, GitHub environment approvals, and audit logs.
- Add policy-as-code (OPA/Conftest or Terraform Cloud/Sentinel), tfsec/Trivy, and scheduled drift plans.
- Never place payment data, passwords, or API keys in `.tfvars`, state, workflow logs, or DAG code.

Cloud Storage uniform bucket-level access uses IAM instead of object ACLs and is recommended for consistent access control. Composer uses a custom worker service account with `roles/composer.worker`; use a real, pinned image version rather than an alias to prevent surprise upgrades. See Google’s [bucket Terraform guide](https://docs.cloud.google.com/storage/docs/terraform-create-bucket-upload-object), [uniform access guidance](https://docs.cloud.google.com/storage/docs/uniform-bucket-level-access), and [Composer Terraform guide](https://docs.cloud.google.com/composer/docs/composer-3/terraform-create-environments).
