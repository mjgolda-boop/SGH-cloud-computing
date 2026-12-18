# =====================================================================
#  Session 12 · Azure Cosmos DB (NoSQL API): the shop as code
# =====================================================================
#  A serverless Cosmos DB account with Session consistency (the default),
#  one database and one container partitioned by /PK, the same key
#  design as the DynamoDB demo table.
#
#  Usage (Azure Cloud Shell, which has Terraform and is already signed in):
#    export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
#    terraform init
#    terraform plan
#    terraform apply         # creating the account takes several minutes
#    terraform destroy       # when you are done
#
#  Serverless: you pay per Request Unit consumed and per GB stored,
#  nothing for an idle container.
# =====================================================================

terraform {
  required_version = ">= 1.5"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
  # The subscription is read from ARM_SUBSCRIPTION_ID (see Usage above).
}

variable "location" {
  description = "Azure region. Check that Cosmos DB serverless is offered there."
  type        = string
  default     = "westeurope"
}

variable "consistency_level" {
  description = "Strong, BoundedStaleness, Session, ConsistentPrefix or Eventual."
  type        = string
  default     = "Session"
}

# Account names are global DNS names, so add a random suffix.
resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-sgh-nosql"
  location = var.location
  tags     = { course = "sgh-cloud-computing", session = "12" }
}

resource "azurerm_cosmosdb_account" "shop" {
  name                = "sgh-shop-${random_string.suffix.result}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  offer_type          = "Standard"
  kind                = "GlobalDocumentDB" # = the native NoSQL API

  capabilities {
    name = "EnableServerless"
  }

  # The signature feature: five consistency levels instead of two.
  consistency_policy {
    consistency_level = var.consistency_level
  }

  geo_location {
    location          = azurerm_resource_group.rg.location
    failover_priority = 0
  }

  tags = { course = "sgh-cloud-computing", session = "12" }
}

resource "azurerm_cosmosdb_sql_database" "shop" {
  name                = "shop"
  resource_group_name = azurerm_resource_group.rg.name
  account_name        = azurerm_cosmosdb_account.shop.name
}

# One container for customers, orders and products (single-container design).
# The partition key decides where each item lives, exactly like PK in DynamoDB.
# A logical partition (all items with one PK value) can hold up to 20 GB.
resource "azurerm_cosmosdb_sql_container" "items" {
  name                  = "items"
  resource_group_name   = azurerm_resource_group.rg.name
  account_name          = azurerm_cosmosdb_account.shop.name
  database_name         = azurerm_cosmosdb_sql_database.shop.name
  partition_key_paths   = ["/PK"]
  partition_key_version = 2

  # Cosmos DB indexes every property by default; a composite index makes
  # "status = X ORDER BY orderDate" cheap, like GSI1 in the DynamoDB demo.
  indexing_policy {
    indexing_mode = "consistent"

    included_path {
      path = "/*"
    }

    composite_index {
      index {
        path  = "/status"
        order = "Ascending"
      }
      index {
        path  = "/orderDate"
        order = "Descending"
      }
    }
  }

  # Items with a "ttl" property (seconds) expire automatically; -1 = on, no default expiry.
  default_ttl = -1
}

output "cosmos_endpoint" {
  value = azurerm_cosmosdb_account.shop.endpoint
}

output "account_name" {
  value = azurerm_cosmosdb_account.shop.name
}
