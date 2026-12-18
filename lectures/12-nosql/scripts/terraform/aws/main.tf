# =====================================================================
#  Session 12 · Amazon DynamoDB: the demo "Shop" table as code
# =====================================================================
#  The same table that nosql-demo-dynamodb-aws.sh creates with the CLI:
#  generic keys PK + SK, one global secondary index GSI1, on-demand billing.
#
#  Usage (Learner Lab terminal or AWS CloudShell, region us-east-1):
#    terraform init
#    terraform plan          # read the last line: "1 to add"
#    terraform apply
#    TABLE=$(terraform output -raw table_name) python3 ../../nosql-demo-load-shop.py
#    terraform destroy       # when you are done
#
#  Works with OpenTofu too (tofu init / plan / apply / destroy).
# =====================================================================

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      course  = "sgh-cloud-computing"
      session = "12"
    }
  }
}

variable "region" {
  description = "AWS region. AWS Academy Learner Lab allows us-east-1 and us-west-2."
  type        = string
  default     = "us-east-1"
}

variable "table_name" {
  description = "Name of the DynamoDB table."
  type        = string
  default     = "Shop"
}

variable "point_in_time_recovery" {
  description = "Keep continuous backups for 35 days (point-in-time recovery). Costs extra storage."
  type        = bool
  default     = false
}

resource "aws_dynamodb_table" "shop" {
  name         = var.table_name
  billing_mode = "PAY_PER_REQUEST" # on-demand: pay per request, nothing when idle

  # The primary key: the partition key decides WHERE an item lives,
  # the sort key orders items INSIDE that partition.
  hash_key  = "PK"
  range_key = "SK"

  # Only key attributes are declared. Every other attribute
  # (name, city, total, status, stock...) is schema-on-read.
  attribute {
    name = "PK"
    type = "S"
  }
  attribute {
    name = "SK"
    type = "S"
  }
  attribute {
    name = "GSI1PK"
    type = "S"
  }
  attribute {
    name = "GSI1SK"
    type = "S"
  }

  # A second question ("all SHIPPED orders in December") gets a second key.
  # Every write to the table is also a write to this index: you pay twice.
  global_secondary_index {
    name            = "GSI1"
    hash_key        = "GSI1PK"
    range_key       = "GSI1SK"
    projection_type = "ALL"
  }

  # Items with an "expires_at" attribute (Unix epoch seconds) are deleted for free.
  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = var.point_in_time_recovery
  }
}

output "table_name" {
  value = aws_dynamodb_table.shop.name
}

output "table_arn" {
  value = aws_dynamodb_table.shop.arn
}
