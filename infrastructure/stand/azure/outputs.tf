output "workstations" {
  description = "Публичные IP рабочих VM"
  value       = { for s, m in module.student : s => m.workstation_public_ip }
}

output "access_file" {
  value = local_sensitive_file.access.filename
}
