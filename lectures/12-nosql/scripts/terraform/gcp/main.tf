# =====================================================================
#  Session 12 · Google Cloud Firestore: the shop as code
# =====================================================================
#  A Firestore database in Native mode in Warsaw (europe-central2) with one
#  composite index: orders by status, newest first, the same question that
#  GSI1 answers in the DynamoDB demo.
#
#  Usage (Cloud Shell, which has Terraform and is already signed in):
#    terraform init
#    terraform plan  -var="project_id=$(gcloud config get-value project)"
#    terraform apply -var="project_id=$(gcloud config get-value project)"
#    terraform destroy -var="project_id=$(gcloud config get-value project)"
#
#  Firestore is serverless: you pay per document operation and per GB
#  stored. The free daily quota covers one database per project, the first
#  one created. If your project already has a Firestore database, this one
#  is billed from the first operation (fractions of a cent for a demo).
# =====================================================================

terraform {
  required_version = ">= 1.5"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

variable "project_id" {
  description = "Your Google Cloud project ID."
  type        = string
}

variable "region" {
  description = "Location of the database. europe-central2 is Warsaw."
  type        = string
  default     = "europe-central2"
}

resource "google_project_service" "firestore" {
  service            = "firestore.googleapis.com"
  disable_on_destroy = false
}

# A named database, so it never collides with a (default) database
# you may already use for something else.
resource "google_firestore_database" "shop" {
  name                    = "sgh-shop"
  location_id             = var.region
  type                    = "FIRESTORE_NATIVE"
  delete_protection_state = "DELETE_PROTECTION_DISABLED"
  deletion_policy         = "DELETE" # terraform destroy really deletes it

  depends_on = [google_project_service.firestore]
}

# Firestore builds single-field indexes automatically. A question that filters
# on one field and sorts by another needs a composite index, defined up front:
# design for the question, not for the data.
resource "google_firestore_index" "orders_by_status_and_date" {
  database   = google_firestore_database.shop.name
  collection = "orders"

  fields {
    field_path = "status"
    order      = "ASCENDING"
  }
  fields {
    field_path = "orderDate"
    order      = "DESCENDING"
  }
}

output "database" {
  value = google_firestore_database.shop.name
}
