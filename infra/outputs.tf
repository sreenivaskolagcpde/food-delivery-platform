output "raw_bucket" {
  value = google_storage_bucket.raw.url
}

output "processed_bucket" {
  value = google_storage_bucket.processed.url
}

output "rejected_bucket" {
  value = google_storage_bucket.rejected.url
}

output "composer_dag_bucket" {
  value = google_composer_environment.main.config[0].dag_gcs_prefix
}

output "airflow_uri" {
  value = google_composer_environment.main.config[0].airflow_uri
}
