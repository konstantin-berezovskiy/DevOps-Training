# Задание 6: модульные тесты конфигурации без обращения к Docker.
# Поддельные провайдеры (mock_provider) возвращают выдуманные значения, поэтому
# даже command = apply ничего не создаёт.   Запуск: tofu test
mock_provider "docker" {}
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
  outputs = { network_id = "net", gateway_name = "gateway" }
}

run "default_servers" {
  command = apply

  assert {
    condition     = local.groups["web"] == tolist(["node1", "node2"])
    error_message = "Группа web должна содержать node1 и node2"
  }
  assert {
    condition     = strcontains(local_file.inventory.content, "[lb]\nnode1 ansible_host=192.168.56.11")
    error_message = "Инвентарь должен содержать группу lb с node1"
  }
  assert {
    condition     = output.lb_url == "http://192.168.56.11:8082"
    error_message = "Адрес балансировщика — node1:8082"
  }
  assert {
    condition     = output.gateway_url == "http://192.168.56.10:8090"
    error_message = "Вход — шлюз на рабочей VM, порт 8090"
  }
}

run "scale_out" {
  command = apply
  variables {
    servers = {
      node1       = { address = "192.168.56.11", roles = ["web", "lb"] }
      node2       = { address = "192.168.56.12", roles = ["web"] }
      workstation = { address = "192.168.56.10", roles = ["web"] }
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
    servers = { node1 = { address = "192.168.56.11", roles = ["cache", "lb"] } }
  }
  expect_failures = [var.servers]
}

run "reject_two_lb" {
  command = plan
  variables {
    servers = {
      node1 = { address = "192.168.56.11", roles = ["lb"] }
      node2 = { address = "192.168.56.12", roles = ["lb"] }
    }
  }
  expect_failures = [var.servers]
}
