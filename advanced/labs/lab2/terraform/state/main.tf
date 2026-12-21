# Задание 4: учётная запись хранения для удалённого состояния ЛР 2.
#   cd state && terraform init && terraform apply -var resource_group_name=$LAB_RESOURCE_GROUP
# Создаёт файл ../state.hcl с параметрами backend (backend не может использовать переменные).
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
  }
}

provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}

variable "resource_group_name" { type = string }

data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}

resource "random_string" "sa" {
  length  = 8
  upper   = false
  special = false
}

resource "azurerm_storage_account" "state" {
  name                            = "tfstate${random_string.sa.result}"
  resource_group_name             = data.azurerm_resource_group.lab.name
  location                        = data.azurerm_resource_group.lab.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  tags                            = { course = "devops-advanced", lab = "lab2" }

  blob_properties {
    versioning_enabled = true # история версий состояния: откат при порче файла
  }
}

resource "azurerm_storage_container" "state" {
  name               = "tfstate"
  storage_account_id = azurerm_storage_account.state.id
}

resource "local_file" "backend" {
  filename = "${path.module}/../state.hcl"
  content  = <<-EOT
    resource_group_name  = "${data.azurerm_resource_group.lab.name}"
    storage_account_name = "${azurerm_storage_account.state.name}"
    container_name       = "${azurerm_storage_container.state.name}"
  EOT
}

output "storage_account_name" { value = azurerm_storage_account.state.name }
