output "state_bucket_name" {
  value = google_storage_bucket.state.name
}

output "terraform_service_account" {
  value = google_service_account.terraform.email
}

output "workload_identity_provider" {
  value = google_iam_workload_identity_pool_provider.github.name
}
