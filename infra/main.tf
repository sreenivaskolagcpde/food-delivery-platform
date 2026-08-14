locals {
  prefix   = "${var.name}-${var.environment}-${var.project_id}"
  services = ["bigquery.googleapis.com", "composer.googleapis.com", "storage.googleapis.com"]
  labels = {
    application = var.name
    environment = var.environment
    managed-by  = "terraform"
  }
}

resource "google_project_service" "apis" {
  for_each           = toset(local.services)
  service            = each.value
  disable_on_destroy = false
}

resource "google_storage_bucket" "raw" {
  name                        = "${local.prefix}-raw"
  location                    = var.region
  labels                      = local.labels
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      age = 90
    }
    action {
      type = "Delete"
    }
  }
}

resource "google_storage_bucket" "processed" {
  name                        = "${local.prefix}-processed"
  location                    = var.region
  labels                      = local.labels
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      age = 365
    }
    action {
      type = "Delete"
    }
  }
}

resource "google_storage_bucket" "rejected" {
  name                        = "${local.prefix}-rejected"
  location                    = var.region
  labels                      = local.labels
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      age = 365
    }
    action {
      type = "Delete"
    }
  }
}

resource "google_bigquery_dataset" "analytics" {
  dataset_id = "food_delivery_${var.environment}"
  location   = var.region
  labels     = local.labels
}

resource "google_bigquery_table" "orders" {
  dataset_id          = google_bigquery_dataset.analytics.dataset_id
  table_id            = "orders"
  deletion_protection = var.environment == "prod"
  schema = jsonencode([
    { name = "order_id", type = "STRING", mode = "REQUIRED" },
    { name = "customer_id", type = "STRING", mode = "REQUIRED" },
    { name = "restaurant_id", type = "STRING", mode = "REQUIRED" },
    { name = "order_total", type = "NUMERIC", mode = "REQUIRED" },
    { name = "order_timestamp", type = "TIMESTAMP", mode = "REQUIRED" },
  ])
}

resource "google_service_account" "composer" {
  account_id   = "composer-worker-${var.environment}"
  display_name = "Composer worker for ${var.environment}"
}

resource "google_project_iam_member" "composer_worker" {
  project = var.project_id
  role    = "roles/composer.worker"
  member  = "serviceAccount:${google_service_account.composer.email}"
}

resource "google_storage_bucket_iam_member" "composer_raw_reader" {
  bucket = google_storage_bucket.raw.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.composer.email}"
}

resource "google_storage_bucket_iam_member" "composer_processed_writer" {
  for_each = toset([google_storage_bucket.processed.name, google_storage_bucket.rejected.name])
  bucket   = each.value
  role     = "roles/storage.objectCreator"
  member   = "serviceAccount:${google_service_account.composer.email}"
}

resource "google_project_iam_member" "composer_bq" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.composer.email}"
}

resource "google_bigquery_dataset_iam_member" "composer_bq_data" {
  dataset_id = google_bigquery_dataset.analytics.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.composer.email}"
}

/*
resource "google_composer_environment" "main" {
  name   = "${var.name}-${var.environment}"
  region = var.region

  config {
    software_config {
      image_version = var.composer_image_version
    }

    node_config {
      service_account = google_service_account.composer.email
    }
  }

  depends_on = [google_project_service.apis, google_project_iam_member.composer_worker]
}
*/