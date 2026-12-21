output "servers" {
  description = "Серверы: имя -> публичный и внутренний IP"
  value       = { for k, m in module.vm : k => { public_ip = m.public_ip, private_ip = m.private_ip } }
}

output "lb_url" {
  value = "http://${module.vm["lb"].public_ip}/"
}

output "ansible_groups" {
  value = local.groups
}
