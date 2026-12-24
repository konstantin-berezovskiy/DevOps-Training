output "servers" {
  description = "Серверы и их роли"
  value       = { for k, s in var.servers : k => "${s.address}: ${join(", ", s.roles)}" }
}

output "lb_url" {
  description = "Балансировщик напрямую"
  value       = local.lb_url
}

output "gateway_url" {
  description = "Вход через шлюз на рабочей VM"
  value       = local.gateway_url
}

output "ansible_groups" {
  value = local.groups
}

output "gateway_name" {
  value = module.network.gateway_name
}
