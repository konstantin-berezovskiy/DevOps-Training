output "workstation_public_ip" { value = azurerm_public_ip.ws.ip_address }
output "workstation_fqdn" { value = azurerm_public_ip.ws.fqdn }
output "node_private_ips" { value = local.node_ips }
output "lab_resource_group" { value = azurerm_resource_group.lab.name }
output "password" {
  value     = random_password.student.result
  sensitive = true
}
