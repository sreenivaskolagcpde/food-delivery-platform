# Food delivery: GCP Terraform pipeline runbook

This is a production-style reference project for a food-order delivery data platform on Google Cloud.

`Order API / POS -> raw GCS bucket -> Cloud Composer DAG -> processed or rejected GCS bucket -> BigQuery orders table`

Terraform manages the cloud infrastructure; Cloud Composer runs Airflow; GitHub Actions is designed to run Terraform by using keyless GitHub OIDC / Workload Identity Federation (WIF).

## Current project details

| Item | Value |
| --- | --- |
| GCP project ID | `e2edplofods-52735` |
| Region | `us-central1` |
| GitHub repository | `sreenivaskolagcpde/food-delivery-platform` |
| Terraform state bucket | `e2edplofods-52735-food-delivery-tfstate` |
| CI/CD service account | `terraform-deployer@e2edplofods-52735.iam.gserviceaccount.com` |

## Why there are two Terraform folders

Both folders are required; they do not create duplicate resources.

| Folder | Creates | When to run it |
| --- | --- | --- |
| `bootstrap/` | State bucket, required base APIs, GitHub OIDC/WIF, and Terraform CI/CD service account | Once initially; only change rarely |
| `infra/` | Food-delivery buckets, BigQuery dataset/table, Composer service account, and Cloud Composer | Normal application deployments |

Terraform needs a GCS bucket before it can use a GCS remote backend. Therefore, bootstrap is applied first. The application stack in `infra/` then stores its state in that bucket at `food-delivery/dev`.

> The bootstrap stack starts with local Terraform state because its remote-state bucket does not yet exist. The state file is ignored by Git. For a larger team, migrate bootstrap state to a separate GCS prefix after the first successful apply.

## Repository structure

```text
food-delivery-platform/
├── bootstrap/              # One-time project foundation
├── infra/                  # Food-delivery cloud resources
├── dags/                   # Airflow DAG source code
├── sample-data/            # Test order event
└── .github/workflows/      # GitHub Actions CI/CD
```

## Prerequisites

- Billing enabled on the GCP project.
- Your Google account has project Owner permission, or the equivalent roles listed below.
- GitHub account with permission to create/use the repository.
- Terraform, Git, GitHub CLI (optional), and Google Cloud CLI installed.

Cloud Composer is a paid managed service. Create it in a `dev` project first, review cost estimates, and expect its creation to take roughly 20–30 minutes.

# Manual setup path (Console and browser)

Use this path if CLI authentication is difficult or you prefer the UI.

## 1. Create the GitHub repository manually

1. Open [Create a new GitHub repository](https://github.com/new).
2. Choose your GitHub account as owner.
3. Repository name: `food-delivery-platform`.
4. Select **Public** (or Private for a real production project).
5. Do **not** initialize with a README, `.gitignore`, or license because this local project already contains them.
6. Click **Create repository**.

Push the local repository:

```powershell
Set-Location "C:\Users\sreen\OneDrive\文档\GCP\Python\Basics\food-delivery-platform"
git branch -M main
git remote add origin https://github.com/YOUR_GITHUB_USERNAME/food-delivery-platform.git
git push -u origin main
```

## 2. Verify or grant bootstrap IAM permissions manually

Open [IAM for project e2edplofods-52735](https://console.cloud.google.com/iam-admin/iam?project=e2edplofods-52735).

1. Search for the bootstrap user's Google account, for example `sreenivaskolagcpde@gmail.com`.
2. Confirm it has **Owner**. Inherited roles are valid and are shown in the Inheritance column.
3. If Owner is prohibited by your organization, click **Grant access**, add the bootstrap user, and assign:

```text
Service Usage Admin
Storage Admin
Service Account Admin
Project IAM Admin
Workload Identity Pool Admin
```

4. Save and wait 2–5 minutes for IAM propagation.

To inspect roles for the CI/CD service account later, search for:

```text
terraform-deployer@e2edplofods-52735.iam.gserviceaccount.com
```

## 3. Add GitHub Actions variables manually

After bootstrap completes, open:

`https://github.com/YOUR_GITHUB_USERNAME/food-delivery-platform/settings/variables/actions`

Create these **Actions variables**:

| Variable | Value |
| --- | --- |
| `GCP_WIF_PROVIDER` | Bootstrap output `workload_identity_provider` |
| `GCP_TERRAFORM_SA` | Bootstrap output `terraform_service_account` |
| `GCP_PROJECT_ID` | `e2edplofods-52735` |
| `TF_STATE_BUCKET` | `e2edplofods-52735-food-delivery-tfstate` |
| `COMPOSER_IMAGE_VERSION` | Value from `infra/terraform.tfvars` |

Create GitHub Environments named `dev` and `prod`. Require reviewers for `prod` before enabling production applies.

# Command-line setup path (Windows PowerShell)

## 1. Install tools

Open PowerShell as Administrator, then run:

```powershell
winget install --id Hashicorp.Terraform -e
winget install --id GitHub.cli -e
winget install --id Google.CloudSDK -e
```

Close and reopen VS Code after installation, then verify:

```powershell
terraform version
git --version
gh --version
gcloud version
```

If Terraform is installed but VS Code does not find it, use this temporary terminal fix, then restart VS Code:

```powershell
$env:Path += ";C:\Users\sreen\AppData\Local\Microsoft\WinGet\Links"
terraform version
```

## 2. Authenticate to Google Cloud

```powershell
gcloud auth login
gcloud config set project e2edplofods-52735
gcloud auth application-default login
```

Use the Google account that has Owner access to the project and click **Allow** for Cloud SDK access in the browser.

Verify normal gcloud access:

```powershell
gcloud auth list
gcloud services list --enabled --project e2edplofods-52735 --limit 5
```

## 3. Configure Terraform variable files

The actual `.tfvars` files are ignored by Git. Create them from examples if they do not exist:

```powershell
Copy-Item bootstrap\terraform.tfvars.example bootstrap\terraform.tfvars
Copy-Item infra\terraform.tfvars.example infra\terraform.tfvars
Copy-Item infra\backend.hcl.example infra\backend.hcl
```

Fill in `project_id`, `github_repository`, and the globally unique state-bucket name. Never commit `.tfvars`, state files, plan files, tokens, or service-account keys.

## 4. Bootstrap commands — run once

```powershell
Set-Location bootstrap
terraform init
terraform fmt -recursive
terraform validate
terraform plan -out bootstrap.tfplan
terraform show bootstrap.tfplan
terraform apply bootstrap.tfplan
terraform output
```

Expected bootstrap outputs:

```text
state_bucket_name = "e2edplofods-52735-food-delivery-tfstate"
terraform_service_account = "terraform-deployer@e2edplofods-52735.iam.gserviceaccount.com"
workload_identity_provider = "projects/PROJECT_NUMBER/locations/global/workloadIdentityPools/github-actions/providers/github-oidc"
```

## 5. Confirm bootstrap is complete

Do not repeatedly run apply. First check state and plan:

```powershell
Set-Location bootstrap
terraform state list
terraform output
terraform plan
```

Success means `terraform state list` contains resources such as:

```text
google_storage_bucket.state
google_service_account.terraform
google_iam_workload_identity_pool.github
google_iam_workload_identity_pool_provider.github
```

And `terraform plan` ends with:

```text
No changes. Your infrastructure matches the configuration.
```

Check the state bucket independently:

```powershell
gcloud storage buckets describe gs://e2edplofods-52735-food-delivery-tfstate
```

## 6. Plan and deploy application infrastructure

Do not run Terraform from the repository root: it intentionally has no `.tf` files. Run Terraform in `infra/` instead.

```powershell
Set-Location ..\infra
terraform init -reconfigure -backend-config=backend.hcl
terraform fmt -recursive
terraform validate
terraform plan -out infra.tfplan
terraform show infra.tfplan
```

Review the plan carefully. It creates three data buckets, BigQuery, Composer IAM, required APIs, and the paid Composer environment. When approved:

```powershell
terraform apply infra.tfplan
terraform output
```

## 7. Deploy the DAG and test an order event

After the Composer environment is ready:

```powershell
$dagBucket = terraform output -raw composer_dag_bucket
gcloud storage cp ..\dags\order_events_pipeline.py "${dagBucket}/order_events_pipeline.py"

$rawBucket = terraform output -raw raw_bucket
gcloud storage cp ..\sample-data\order-001.json "${rawBucket}/orders/order-001.json"
```

Open the Airflow URL from `terraform output -raw airflow_uri`, run `food_delivery_order_events`, then confirm data is available in BigQuery.

# Bucket CRUD with Terraform

Terraform manages desired infrastructure state, not the individual JSON order objects written by the application.

```powershell
# Create declared buckets
terraform apply

# Read infrastructure state and detect drift
terraform state show 'google_storage_bucket.raw'
terraform plan -refresh-only

# Update: edit a .tf argument, then review and apply
terraform plan
terraform apply

# Destroy is for dev-only teardown; review before applying.
terraform plan -destroy
```

For application object upload/read/delete, use a dedicated application service account with only required bucket-object roles. Never use the Terraform deployment identity in the food-order API.

# Git and CI/CD flow

```powershell
git status
git add .
git commit -m "feat: describe change"
git push origin main
```

- Pull request: formatting, validation, and Terraform plan.
- Push to `main`: apply to `dev` after GitHub environment checks.
- Production: use a separate project/state prefix and a protected `prod` GitHub Environment with required reviewers.
- Use release tags such as `v1.0.0` for production releases.

The workflow uses GitHub OIDC/WIF rather than a long-lived service-account JSON key.

# Troubleshooting notes from this setup

## `Error: No configuration files`

**Cause:** `terraform plan` was run from the repository root.

**Solution:** Run it from a Terraform module folder:

```powershell
terraform -chdir=bootstrap plan
terraform -chdir=infra plan
```

## `terraform` is not recognized in VS Code PowerShell

**Cause:** VS Code was open before Terraform was installed and has an old PATH.

**Solution:** Restart all VS Code windows. For the current terminal only:

```powershell
$env:Path += ";C:\Users\sreen\AppData\Local\Microsoft\WinGet\Links"
terraform version
```

## GitHub CLI says `To get started with GitHub CLI, please run: gh auth login`

**Cause:** GitHub CLI is not authenticated, or an invalid `GITHUB_TOKEN`/proxy environment variable overrides the login.

**Solution:** The easiest path is to create the GitHub repository manually in the browser, then add the remote and push with Git. GitHub CLI is optional.

If you use GitHub CLI, clear only the current terminal session first:

```powershell
Remove-Item Env:GITHUB_TOKEN -ErrorAction SilentlyContinue
Remove-Item Env:GH_TOKEN -ErrorAction SilentlyContinue
Remove-Item Env:HTTPS_PROXY -ErrorAction SilentlyContinue
Remove-Item Env:HTTP_PROXY -ErrorAction SilentlyContinue
Remove-Item Env:ALL_PROXY -ErrorAction SilentlyContinue
gh auth login --hostname github.com --git-protocol https --web
```

The device/browser code comes from the terminal or clipboard; it is not sent to the Git commit email address.

## Terraform provider download fails with `proxyconnect tcp 127.0.0.1:9`

**Cause:** Broken proxy environment variables point to a local proxy that is not running.

**Solution:** Clear them only for the current terminal, then rerun `terraform init`:

```powershell
Remove-Item Env:HTTPS_PROXY -ErrorAction SilentlyContinue
Remove-Item Env:HTTP_PROXY -ErrorAction SilentlyContinue
Remove-Item Env:ALL_PROXY -ErrorAction SilentlyContinue
terraform init
```

## Terraform says IAM permission is denied, but Console shows Owner

**Cause:** Terraform is using stale or different Application Default Credentials (ADC). `gcloud auth login` may work while Terraform uses a different credential source.

**Immediate workaround:** use a temporary token from the verified gcloud session:

```powershell
$env:GOOGLE_OAUTH_ACCESS_TOKEN = gcloud auth print-access-token
terraform plan
Remove-Item Env:GOOGLE_OAUTH_ACCESS_TOKEN -ErrorAction SilentlyContinue
```

**Permanent fix:** refresh ADC with the correct Google account:

```powershell
gcloud auth application-default revoke
gcloud auth application-default login
```

Then sign in as the account that has Owner permissions and click **Allow**.

## Terraform HCL errors about `;` or a single-line block

**Cause:** Terraform HCL does not allow semicolons between arguments or multiple arguments inside a one-line block.

**Solution:** Use one argument per line, then format and validate:

```powershell
terraform fmt -recursive
terraform validate
```

## Useful operational commands

```powershell
terraform state list
terraform plan -refresh-only
terraform apply -refresh-only
terraform providers lock -platform=windows_amd64 -platform=linux_amd64
terraform import google_storage_bucket.raw projects/PROJECT_ID/buckets/BUCKET_NAME
```

Avoid `-auto-approve` for manual production work. Avoid `-target` except for reviewed break-glass recovery. Never commit `.tfvars`, `.tfstate`, `.tfplan`, tokens, or secrets.

# Production hardening checklist

- Separate `dev`, `stage`, and `prod` GCP projects and Terraform state prefixes.
- Use private Composer, Cloud NAT, Secret Manager, Cloud KMS/CMEK, budgets, alerts, and organization policies where needed.
- Protect `main`, require code review and passing plans, and require GitHub Environment approval for production.
- Add policy-as-code, security scanning, scheduled drift detection, audit log monitoring, and backup/restore testing.
- Use dedicated least-privilege service accounts for the API, Composer, and CI/CD.

Cloud Storage uniform bucket-level access uses IAM instead of object ACLs and is recommended for consistent access control. Composer uses a custom worker service account with `roles/composer.worker`; pin a real Composer image version to avoid unexpected upgrades. See the official [Cloud Storage Terraform guide](https://docs.cloud.google.com/storage/docs/terraform-create-bucket-upload-object), [uniform access guidance](https://docs.cloud.google.com/storage/docs/uniform-bucket-level-access), and [Composer Terraform guide](https://docs.cloud.google.com/composer/docs/composer-3/terraform-create-environments).
