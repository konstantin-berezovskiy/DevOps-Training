output "servers" {
  description = "Серверы и их роли"
  value       = { for k, s in var.servers : k => "${s.address}: ${join(", ", s.roles)}" }
}

output "lb_url" {
  value = local.lb_url
}

output "ansible_groups" {
  value = local.groups
}

output "nsg_name" {
  value = module.network.nsg_name
}
