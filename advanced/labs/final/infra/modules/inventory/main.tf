# Инвентарь Ansible из описания серверов: роль control — управляющий узел, worker — рабочий
terraform {
  required_providers {
    local = { source = "hashicorp/local" }
  }
}

variable "servers" { type = map(object({ address = string, role = string })) }
variable "ssh_user" { type = string }
variable "registry" { type = string }
variable "filename" { type = string }

resource "local_file" "this" {
  filename        = var.filename
  file_permission = "0644"
  content = templatefile("${path.module}/inventory.ini.tftpl", {
    groups   = { for role in ["control", "worker"] : role => { for k, s in var.servers : k => s.address if s.role == role } }
    user     = var.ssh_user
    registry = var.registry
  })
}

output "content" { value = local_file.this.content }
