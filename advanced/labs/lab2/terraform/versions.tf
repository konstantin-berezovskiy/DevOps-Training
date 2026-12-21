terraform {
  required_version = ">= 1.10"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
    http    = { source = "hashicorp/http", version = "~> 3.4" }
  }
}

# Вход через управляемое удостоверение рабочей VM (ARM_USE_MSI, ARM_SUBSCRIPTION_ID задаёт стенд)
provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}
