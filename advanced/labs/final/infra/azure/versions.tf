terraform {
  required_version = ">= 1.10"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
    docker  = { source = "kreuzwerker/docker", version = "~> 4.0" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
  }

  # Удалённое состояние в Azure Storage: terraform init -backend-config=state.hcl (файл создаёт каталог state/)
  backend "azurerm" {
    use_msi = true
    key     = "final.terraform.tfstate"
  }
}

# Вход через управляемое удостоверение рабочей VM (ARM_USE_MSI, ARM_SUBSCRIPTION_ID задаёт стенд)
provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}

provider "docker" {}
