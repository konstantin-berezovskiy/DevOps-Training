locals {
  base     = "${var.prefix}-${var.name}"
  tags     = merge(var.tags, { student = var.name })
  node_ips = [for i in range(var.node_count) : cidrhost("10.10.1.0/24", 11 + i)]
  image = {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

# --- Пароль и ключ слушателя ---------------------------------------------
resource "random_password" "student" {
  length           = 14
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  special          = true
  override_special = "!#%+-="
}

# Ключ, которым рабочая VM ходит на узлы (Ansible)
resource "tls_private_key" "ansible" {
  algorithm = "ED25519"
}

# --- Группы ресурсов -------------------------------------------------------
# Стенд слушателя: управляется преподавателем
resource "azurerm_resource_group" "stand" {
  name     = "${local.base}-stand-rg"
  location = var.location
  tags     = local.tags
}

# Песочница для ЛР 4 и итоговой ЛР: здесь слушатель создаёт ресурсы Terraform-ом
resource "azurerm_resource_group" "lab" {
  name     = "${local.base}-lab-rg"
  location = var.location
  tags     = local.tags
}

# --- Сеть ------------------------------------------------------------------
resource "azurerm_virtual_network" "this" {
  name                = "${local.base}-vnet"
  address_space       = ["10.10.0.0/16"]
  location            = var.location
  resource_group_name = azurerm_resource_group.stand.name
  tags                = local.tags
}

resource "azurerm_subnet" "this" {
  name                 = "lab"
  resource_group_name  = azurerm_resource_group.stand.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = ["10.10.1.0/24"]
}

resource "azurerm_network_security_group" "this" {
  name                = "${local.base}-nsg"
  location            = var.location
  resource_group_name = azurerm_resource_group.stand.name
  tags                = local.tags

  security_rule {
    name                       = "ssh-from-classroom"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefixes    = var.allowed_source_cidrs
    destination_address_prefix = "*"
  }

  # Демонстрация контейнеров (ЛР 1, 3): 80, 8080, 5106, 5200
  security_rule {
    name                       = "web-from-classroom"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = ["80", "8080", "5106", "5200"]
    source_address_prefixes    = var.allowed_source_cidrs
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  subnet_id                 = azurerm_subnet.this.id
  network_security_group_id = azurerm_network_security_group.this.id
}

# --- Рабочая VM ------------------------------------------------------------
resource "azurerm_public_ip" "ws" {
  name                = "${local.base}-ws-pip"
  location            = var.location
  resource_group_name = azurerm_resource_group.stand.name
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "${local.base}-ws-${substr(md5(azurerm_resource_group.stand.id), 0, 6)}"
  tags                = local.tags
}

resource "azurerm_network_interface" "ws" {
  name                = "${local.base}-ws-nic"
  location            = var.location
  resource_group_name = azurerm_resource_group.stand.name
  tags                = local.tags

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = azurerm_subnet.this.id
    private_ip_address_allocation = "Static"
    private_ip_address            = "10.10.1.10"
    public_ip_address_id          = azurerm_public_ip.ws.id
  }
}

locals {
  inventory = templatefile("${path.module}/templates/inventory.ini.tftpl", {
    node_ips = local.node_ips
    user     = var.admin_username
  })

  ws_cloud_init = templatefile("${path.module}/templates/workstation.yaml.tftpl", {
    user        = var.admin_username
    private_key = tls_private_key.ansible.private_key_openssh
    public_key  = tls_private_key.ansible.public_key_openssh
    inventory   = local.inventory
    script      = var.workstation_script
    lab_rg      = azurerm_resource_group.lab.name
    node_ips    = local.node_ips
  })

  node_cloud_init = templatefile("${path.module}/templates/node.yaml.tftpl", {
    user   = var.admin_username
    script = var.node_script
  })
}

resource "azurerm_linux_virtual_machine" "ws" {
  name                            = "${local.base}-ws"
  computer_name                   = "workstation"
  location                        = var.location
  resource_group_name             = azurerm_resource_group.stand.name
  size                            = var.workstation_size
  admin_username                  = var.admin_username
  admin_password                  = random_password.student.result
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.ws.id]
  custom_data                     = base64encode(local.ws_cloud_init)
  tags                            = local.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = tls_private_key.ansible.public_key_openssh
  }

  dynamic "admin_ssh_key" {
    for_each = var.instructor_key == "" ? [] : [var.instructor_key]
    content {
      username   = var.admin_username
      public_key = admin_ssh_key.value
    }
  }

  identity {
    type = "SystemAssigned"
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 64
  }

  source_image_reference {
    publisher = local.image.publisher
    offer     = local.image.offer
    sku       = local.image.sku
    version   = local.image.version
  }
}

# Рабочая VM может управлять песочницей: az login --identity / ARM_USE_MSI=true
resource "azurerm_role_assignment" "ws_lab_contributor" {
  scope                = azurerm_resource_group.lab.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_linux_virtual_machine.ws.identity[0].principal_id
}

# --- Управляемые узлы (Ansible) -------------------------------------------
resource "azurerm_network_interface" "node" {
  count               = var.node_count
  name                = "${local.base}-node${count.index + 1}-nic"
  location            = var.location
  resource_group_name = azurerm_resource_group.stand.name
  tags                = local.tags

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = azurerm_subnet.this.id
    private_ip_address_allocation = "Static"
    private_ip_address            = local.node_ips[count.index]
  }
}

resource "azurerm_linux_virtual_machine" "node" {
  count                 = var.node_count
  name                  = "${local.base}-node${count.index + 1}"
  computer_name         = "node${count.index + 1}"
  location              = var.location
  resource_group_name   = azurerm_resource_group.stand.name
  size                  = var.node_size
  admin_username        = var.admin_username
  network_interface_ids = [azurerm_network_interface.node[count.index].id]
  custom_data           = base64encode(local.node_cloud_init)
  tags                  = local.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = tls_private_key.ansible.public_key_openssh
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = local.image.publisher
    offer     = local.image.offer
    sku       = local.image.sku
    version   = local.image.version
  }
}

# --- Автоотключение на ночь ------------------------------------------------
resource "azurerm_dev_test_global_vm_shutdown_schedule" "this" {
  for_each = var.shutdown_time == "" ? {} : merge(
    { ws = azurerm_linux_virtual_machine.ws.id },
    { for i, vm in azurerm_linux_virtual_machine.node : "node${i + 1}" => vm.id }
  )

  virtual_machine_id    = each.value
  location              = var.location
  enabled               = true
  daily_recurrence_time = var.shutdown_time
  timezone              = var.shutdown_timezone

  notification_settings {
    enabled = false
  }
}
