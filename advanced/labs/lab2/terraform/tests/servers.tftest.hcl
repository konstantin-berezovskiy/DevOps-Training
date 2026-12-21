# Задание 2: модульные тесты конфигурации без обращения к Azure.
# Поддельные провайдеры (mock_provider) возвращают выдуманные значения, поэтому
# даже command = apply ничего не создаёт.   Запуск: terraform test
mock_provider "azurerm" {
  mock_data "azurerm_resource_group" {
    defaults = { location = "westeurope" }
  }
}
mock_provider "local" {}
mock_provider "random" {}
mock_provider "http" {
  mock_data "http" {
    defaults = { status_code = 200 }
  }
}

# Модуль сети подменяется готовыми выходными значениями: проверяем логику корневой конфигурации
override_module {
  target  = module.network
  outputs = { subnet_id = "/subscriptions/0/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s", nsg_name = "nsg" }
}

variables {
  resource_group_name = "test-rg"
  allowed_cidr        = "203.0.113.10/32"
}

run "default_servers" {
  command = apply

  assert {
    condition     = local.groups["web"] == tolist(["node1", "node2"])
    error_message = "Группа web должна содержать node1 и node2"
  }
  assert {
    condition     = strcontains(local_file.inventory.content, "[lb]\nnode1 ansible_host=10.10.1.11")
    error_message = "Инвентарь должен содержать группу lb с node1"
  }
  assert {
    condition     = output.lb_url == "http://10.10.1.11:8082"
    error_message = "Адрес балансировщика — node1:8082"
  }
}

run "scale_out" {
  command = apply
  variables {
    servers = {
      node1       = { address = "10.10.1.11", roles = ["web", "lb"] }
      node2       = { address = "10.10.1.12", roles = ["web"] }
      workstation = { address = "10.10.1.10", roles = ["web"] }
    }
  }
  assert {
    condition     = length(local.groups["web"]) == 3
    error_message = "После масштабирования в группе web должно быть 3 сервера"
  }
}

run "reject_bad_role" {
  command = plan
  variables {
    servers = { node1 = { address = "10.10.1.11", roles = ["cache", "lb"] } }
  }
  expect_failures = [var.servers]
}

run "reject_two_lb" {
  command = plan
  variables {
    servers = {
      node1 = { address = "10.10.1.11", roles = ["lb"] }
      node2 = { address = "10.10.1.12", roles = ["lb"] }
    }
  }
  expect_failures = [var.servers]
}
