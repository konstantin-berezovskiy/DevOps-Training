output "vm_public_ip" {
  description = "Внешний IP-адрес VM"
  value       = azurerm_public_ip.vm.ip_address
}

output "ssh_command" {
  value = "ssh ${var.admin_username}@${azurerm_public_ip.vm.ip_address}"
}

output "web_url" {
  value = "http://${azurerm_public_ip.vm.ip_address}"
}

output "acr_login_server" {
  value = azurerm_container_registry.acr.login_server
}
