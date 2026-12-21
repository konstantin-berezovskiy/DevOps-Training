data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}

resource "random_string" "suffix" {
  length  = 4
  upper   = false
  special = false
}

locals {
  name = "${var.prefix}-${random_string.suffix.result}"
  # Имена групп Ansible -> список серверов: { web = ["web1", "web2"], lb = ["lb"] }
  groups = { for role in distinct([for s in values(var.servers) : s.role]) :
    role => sort([for name, s in var.servers : name if s.role == role])
  }
}

module "network" {
  source              = "./modules/network"
  name                = local.name
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = var.location
  address_space       = "10.50.0.0/16"
  tags                = var.tags

  rules = {
    ssh       = { priority = 100, port = 22, source = var.allowed_cidr }
    http      = { priority = 110, port = 80, source = var.allowed_cidr }
    http-vnet = { priority = 120, port = 80, source = "VirtualNetwork" }
  }
}

module "vm" {
  source   = "./modules/linux-vm"
  for_each = var.servers

  name                = "${local.name}-${each.key}"
  computer_name       = each.key
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = var.location
  subnet_id           = module.network.subnet_id
  size                = each.value.size
  admin_username      = var.admin_username
  ssh_public_key      = file(pathexpand(var.ssh_public_key_path))
  tags                = merge(var.tags, { role = each.value.role })
}

# Инвентарь Ansible из состояния Terraform
resource "local_file" "inventory" {
  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0644"
  content = templatefile("${path.module}/templates/inventory.ini.tftpl", {
    groups  = local.groups
    servers = { for k, m in module.vm : k => m }
    user    = var.admin_username
  })
}

# Интеграция: после создания или замены VM запустить плейбук (задание 5)
resource "terraform_data" "ansible" {
  count            = var.run_ansible ? 1 : 0
  triggers_replace = [for m in module.vm : m.id]

  provisioner "local-exec" {
    working_dir = "${path.module}/../ansible"
    command     = "ansible all -m wait_for_connection -a timeout=300 && ansible-playbook site.yml"
    environment = { ANSIBLE_FORCE_COLOR = "1" }
  }

  depends_on = [local_file.inventory]
}

# Проверка после apply: балансировщик отвечает (не блокирует apply, только предупреждает)
check "lb_responds" {
  data "http" "lb" {
    url = "http://${module.vm["lb"].public_ip}/"
  }
  assert {
    condition     = data.http.lb.status_code == 200
    error_message = "Балансировщик http://${module.vm["lb"].public_ip}/ не отвечает 200 — запустите Ansible."
  }
}
