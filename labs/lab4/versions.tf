terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

# Вход через управляемое удостоверение рабочей VM:
# переменные окружения ARM_USE_MSI=true и ARM_SUBSCRIPTION_ID задал стенд.
provider "azurerm" {
  features {}
  # У удостоверения есть права только на свою группу ресурсов,
  # поэтому провайдер не должен регистрировать поставщиков ресурсов в подписке.
  resource_provider_registrations = "none"
}
