# Вариант Hyper-V: шлюз и инвентарь. Роль облака выполняет Docker на рабочей VM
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
