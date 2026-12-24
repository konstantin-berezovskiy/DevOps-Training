# Вариант Azure: сеть и группа безопасности в песочнице, шлюз на рабочей VM, инвентарь Ansible
data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}

module "network" {
  source              = "./modules/network"
  name                = "final"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = data.azurerm_resource_group.lab.location
  address_space       = "10.61.0.0/16"
  tags                = var.tags

  # SSH для администратора и по правилу на каждый маршрут шлюза
  rules = merge(
    { ssh = { priority = 100, port = 22, source = var.admin_cidr } },
    { for i, k in sort(keys(var.routes)) : k => { priority = 200 + i, port = var.routes[k].node_port, source = "VirtualNetwork" } },
  )
}

module "gateway" {
  source        = "../modules/gateway"
  name          = "final"
  nodes         = [for s in values(var.servers) : s.address]
  allowed_cidrs = var.allowed_cidrs
  routes        = var.routes
}

module "inventory" {
  source   = "../modules/inventory"
  servers  = var.servers
  ssh_user = var.ssh_user
  registry = "${var.workstation}:5050"
  filename = "${path.module}/../../ansible/inventory.ini"
}
