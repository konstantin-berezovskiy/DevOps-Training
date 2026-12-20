# ЛР 4, задание 1-2: первая конфигурация — сеть в корневом модуле.
# В задании 4 эти ресурсы переносятся в модуль modules/network (см. moved.tf).
data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}

resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

locals {
  name     = "${var.prefix}-${random_string.suffix.result}"
  location = data.azurerm_resource_group.lab.location
}

resource "azurerm_virtual_network" "this" {
  name                = "${local.name}-vnet"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  address_space       = [var.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  name                 = "default"
  resource_group_name  = data.azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.address_space, 8, 1)]
}

resource "azurerm_network_security_group" "this" {
  name                = "${local.name}-nsg"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  tags                = var.tags

  dynamic "security_rule" {
    for_each = { for i, port in [22, 80] : port => i }
    content {
      name                       = "allow-${security_rule.key}"
      priority                   = 100 + security_rule.value * 10
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = tostring(security_rule.key)
      source_address_prefix      = var.allowed_cidr
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  subnet_id                 = azurerm_subnet.this.id
  network_security_group_id = azurerm_network_security_group.this.id
}
