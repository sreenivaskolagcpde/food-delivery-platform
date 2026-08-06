variable "project_id" {
  type = string
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "name" {
  type    = string
  default = "food-delivery"
}

variable "composer_image_version" {
  description = "Pinned Composer 3 version from GCP supported versions."
  type        = string
}
