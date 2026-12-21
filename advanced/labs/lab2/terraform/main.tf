data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}

resource "random_string" "suffix" {
  length  = 4
  upper   = false
  special = false
}

locals {
  name     = "${var.prefix}-${random_string.suffix.result}"
  location = coalesce(var.location, data.azurerm_resource_group.lab.location)
  # Группы Ansible -> список серверов: { web = ["node1", "node2"], lb = ["node1"] }
  groups = { for role in sort(distinct(flatten([for s in values(var.servers) : s.roles]))) :
    role => sort([for name, s in var.servers : name if contains(s.roles, role)])
  }
  lb_host = local.groups["lb"][0]
  lb_url  = "http://${var.servers[local.lb_host].address}:${var.lb_port}"
}

# Облачная часть: сеть и NSG с правилами для портов ЛР 2 (модуль, dynamic, for_each)
module "network" {
  source              = "./modules/network"
  name                = local.name
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  address_space       = "10.50.0.0/16"
  tags                = var.tags

  rules = {
    ssh      = { priority = 100, port = 22, source = var.allowed_cidr }
    lb       = { priority = 110, port = var.lb_port, source = var.allowed_cidr }
    web-vnet = { priority = 120, port = var.web_port, source = "VirtualNetwork" }
  }
}

# Инвентарь Ansible из описания серверов
resource "local_file" "inventory" {
  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0644"
  content = templatefile("${path.module}/templates/inventory.ini.tftpl", {
    groups   = local.groups
    servers  = var.servers
    user     = var.ssh_user
    web_port = var.web_port
    lb_port  = var.lb_port
  })
}

# Интеграция: изменился инвентарь (состав серверов, роли, порты) -> запустить плейбук
resource "terraform_data" "ansible" {
  count            = var.run_ansible ? 1 : 0
  triggers_replace = [sha1(local_file.inventory.content)]

  provisioner "local-exec" {
    working_dir = "${path.module}/../ansible"
    command     = "ansible all -m ping && ansible-playbook site.yml"
    environment = { ANSIBLE_FORCE_COLOR = "1" }
  }
}

# Проверка после apply: балансировщик отвечает (не блокирует apply, только предупреждает)
check "lb_responds" {
  data "http" "lb" {
    url = "${local.lb_url}/health"
  }
  assert {
    condition     = data.http.lb.status_code == 200
    error_message = "Балансировщик ${local.lb_url}/health не отвечает 200 — запустите Ansible."
  }
}
