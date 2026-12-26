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
  # Подсеть приватная: выход в интернет — через NAT Gateway ниже
  default_outbound_access_enabled = false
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

  # Приложения и веб-интерфейсы обоих курсов (список — var.web_ports)
  security_rule {
    name                       = "web-from-classroom"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = var.web_ports
    source_address_prefixes    = var.allowed_source_cidrs
    destination_address_prefix = "*"
  }

  # Итоговый тест (порт 8002) для класса, если остальные порты классу закрыты
  dynamic "security_rule" {
    for_each = length(var.quiz_source_cidrs) > 0 ? [1] : []
    content {
      name                       = "quiz-from-class"
      priority                   = 120
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "8002"
      source_address_prefixes    = var.quiz_source_cidrs
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  subnet_id                 = azurerm_subnet.this.id
  network_security_group_id = azurerm_network_security_group.this.id
}

# Узлам без публичного IP нужен интернет (apt, Docker)
resource "azurerm_public_ip" "nat" {
  name                = "${local.base}-nat-ip"
  location            = var.location
  resource_group_name = azurerm_resource_group.stand.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_nat_gateway" "this" {
  name                    = "${local.base}-nat"
  location                = var.location
  resource_group_name     = azurerm_resource_group.stand.name
  sku_name                = "Standard"
  idle_timeout_in_minutes = 10
  tags                    = local.tags
}

resource "azurerm_nat_gateway_public_ip_association" "this" {
  nat_gateway_id       = azurerm_nat_gateway.this.id
  public_ip_address_id = azurerm_public_ip.nat.id
}

resource "azurerm_subnet_nat_gateway_association" "this" {
  subnet_id      = azurerm_subnet.this.id
  nat_gateway_id = azurerm_nat_gateway.this.id
  depends_on     = [azurerm_nat_gateway_public_ip_association.this]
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
    name                          = "ipconfig1"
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

  hosts = join("", [for i, ip in local.node_ips : "${ip} node${i + 1}\n"])

  # Общие с Bicep шаблоны cloud-init: метки @@ИМЯ@@
  ws_values = {
    USER                   = var.admin_username
    PRIVATE_KEY_B64        = base64encode(tls_private_key.ansible.private_key_openssh)
    PUBLIC_KEY_B64         = base64encode(tls_private_key.ansible.public_key_openssh)
    INVENTORY_B64          = base64encode(local.inventory)
    HOSTS_B64              = base64encode(local.hosts)
    LAB_RG                 = azurerm_resource_group.lab.name
    SUBSCRIPTION_ID        = var.subscription_id
    PUBLIC_IP              = azurerm_public_ip.ws.ip_address
    WORKSTATION_SCRIPT_B64 = filebase64("${var.stand_dir}/scripts/install-workstation.sh")
    ADVANCED_SCRIPT_B64    = filebase64("${var.stand_dir}/scripts/install-advanced.sh")
    ADVANCED_NODES_B64     = filebase64("${var.stand_dir}/scripts/advanced-nodes.yml")
    ADVANCED               = tostring(var.advanced)
  }
  # split по @@ даёт по очереди текст и имена меток
  ws_parts      = split("@@", file("${var.stand_dir}/cloud-init/workstation.yaml"))
  ws_cloud_init = join("", [for i, part in local.ws_parts : i % 2 == 1 ? local.ws_values[part] : part])

  node_cloud_init = replace(
    replace(file("${var.stand_dir}/cloud-init/node.yaml"), "@@USER@@", var.admin_username),
    "@@NODE_SCRIPT_B64@@", filebase64("${var.stand_dir}/scripts/install-node.sh")
  )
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
    for_each = toset(var.instructor_keys)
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

  depends_on = [azurerm_subnet_nat_gateway_association.this, azurerm_subnet_network_security_group_association.this]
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
    name                          = "ipconfig1"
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

  depends_on = [azurerm_subnet_nat_gateway_association.this, azurerm_subnet_network_security_group_association.this]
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
