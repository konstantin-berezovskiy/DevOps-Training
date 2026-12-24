resource "random_string" "suffix" {
  length  = 4
  upper   = false
  special = false
}

locals {
  name = "${var.prefix}-${random_string.suffix.result}"
  # Группы Ansible -> список серверов: { web = ["node1", "node2"], lb = ["node1"] }
  groups = { for role in sort(distinct(flatten([for s in values(var.servers) : s.roles]))) :
    role => sort([for name, s in var.servers : name if contains(s.roles, role)])
  }
  lb_host = local.groups["lb"][0]
  lb_url  = "http://${var.servers[local.lb_host].address}:${var.lb_port}"
  # Вход для пользователей: шлюз на рабочей VM, который пересылает запросы балансировщику
  gateway_url = "http://${var.workstation_address}:${var.gateway_port}"
}

# «Облачная» часть: сеть и входной шлюз с правилами доступа (модуль, dynamic, for_each)
module "network" {
  source        = "./modules/network"
  name          = local.name
  address_space = "10.50.0.0/16"
  tags          = var.tags

  rules = {
    lb   = { port = var.gateway_port, target = "${var.servers[local.lb_host].address}:${var.lb_port}", source = var.allowed_cidr }
    diag = { port = var.gateway_port + 1, target = "${var.servers[local.lb_host].address}:${var.web_port}", source = "${var.workstation_address}/32" }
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

# Проверка после apply: приложение отвечает через шлюз (не блокирует apply, только предупреждает)
check "lb_responds" {
  data "http" "lb" {
    url        = "${local.gateway_url}/health"
    depends_on = [module.network, terraform_data.ansible]
    retry {
      attempts     = 3 # шлюз после создания поднимается не мгновенно
      min_delay_ms = 1000
    }
  }
  assert {
    condition     = data.http.lb.status_code == 200
    error_message = "Шлюз ${local.gateway_url}/health не отвечает 200 — запустите Ansible."
  }
}
