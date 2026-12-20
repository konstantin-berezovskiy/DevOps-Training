# Существующая группа ресурсов: создавать группы удостоверению нельзя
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

module "network" {
  source              = "./modules/network"
  name                = local.name
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  address_space       = var.address_space
  allowed_cidr        = var.allowed_cidr
  allowed_ports       = [22, 80]
  tags                = var.tags
}

resource "azurerm_public_ip" "vm" {
  name                = "${local.name}-pip"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_network_interface" "vm" {
  name                = "${local.name}-nic"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  tags                = var.tags

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = module.network.subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.vm.id
  }
}

resource "azurerm_linux_virtual_machine" "vm" {
  name                  = "${local.name}-vm"
  computer_name         = "web"
  resource_group_name   = data.azurerm_resource_group.lab.name
  location              = local.location
  size                  = var.vm_size
  admin_username        = var.admin_username
  network_interface_ids = [azurerm_network_interface.vm.id]
  custom_data = base64encode(templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
    title = "Создано Terraform: ${local.name}"
  }))
  tags = var.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

resource "azurerm_container_registry" "acr" {
  name                = "acr${var.prefix}${random_string.suffix.result}"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = var.tags
}
