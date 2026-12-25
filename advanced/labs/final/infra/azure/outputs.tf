output "urls" {
  description = "Адреса приложений через шлюз"
  value       = { for k, r in var.routes : k => "http://${var.workstation}:${r.port}" }
}

output "gateway" { value = module.gateway.name }

output "nsg_name" { value = module.network.nsg_name }
