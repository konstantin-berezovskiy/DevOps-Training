terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
    tls     = { source = "hashicorp/tls", version = "~> 4.0" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
  }
}

provider "azurerm" {
  features {
    resource_group {
      # Позволяет удалить группы, где слушатели создали свои ресурсы.
      prevent_deletion_if_contains_resources = false
    }
  }
  subscription_id = var.subscription_id
}
