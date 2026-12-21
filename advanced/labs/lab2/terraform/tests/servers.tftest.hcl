# Задание 6: модульные тесты конфигурации без обращения к Azure.
# Поддельные провайдеры (mock_provider) возвращают выдуманные значения атрибутов, поэтому
# даже command = apply ничего не создаёт.   Запуск: terraform test
mock_provider "azurerm" {
  mock_data "azurerm_resource_group" {
    defaults = { location = "swedencentral" }
  }
}
mock_provider "local" {}
mock_provider "random" {}
mock_provider "http" {
  mock_data "http" {
    defaults = { status_code = 200 }
  }
}

# Модули подменяются готовыми выходными значениями: проверяем логику корневой конфигурации
override_module {
  target  = module.network
  outputs = { subnet_id = "/subscriptions/0/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s", nsg_name = "nsg" }
}
override_module {
  target  = module.vm
  outputs = { id = "vm-id", public_ip = "198.51.100.10", private_ip = "10.50.1.4" }
}

variables {
  resource_group_name = "test-rg"
  allowed_cidr        = "203.0.113.10/32"
  ssh_public_key_path = "./tests/test_key.pub"
}

run "default_servers" {
  command = apply

  assert {
    condition     = length(module.vm) == 3
    error_message = "По умолчанию должно быть 3 сервера"
  }
  assert {
    condition     = local.groups["web"] == tolist(["web1", "web2"])
    error_message = "Группа web должна содержать web1 и web2"
  }
  assert {
    condition     = strcontains(local_file.inventory.content, "[lb]\nlb ansible_host=198.51.100.10")
    error_message = "Инвентарь должен содержать группу lb с адресом сервера"
  }
}

run "scale_out" {
  command = apply
  variables {
    servers = {
      web1 = { role = "web" }
      web2 = { role = "web" }
      web3 = { role = "web" }
      lb   = { role = "lb" }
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
    servers = { x = { role = "cache" } }
  }
  expect_failures = [var.servers]
}
