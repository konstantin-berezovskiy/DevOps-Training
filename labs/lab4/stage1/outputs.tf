output "vnet_name" {
  value = azurerm_virtual_network.this.name
}

output "subnet_prefix" {
  value = azurerm_subnet.this.address_prefixes[0]
}
