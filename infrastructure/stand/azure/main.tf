module "student" {
  source   = "./modules/student"
  for_each = toset(var.students)

  name                 = each.key
  prefix               = var.prefix
  location             = var.location
  admin_username       = var.admin_username
  workstation_size     = var.workstation_size
  node_size            = var.node_size
  node_count           = var.node_count
  allowed_source_cidrs = var.allowed_source_cidrs
  shutdown_time        = var.shutdown_time
  shutdown_timezone    = var.shutdown_timezone
  tags                 = var.tags
  workstation_script   = file("${path.module}/../scripts/install-workstation.sh")
  node_script          = file("${path.module}/../scripts/install-node.sh")
  instructor_key       = var.instructor_ssh_public_key
}

# Карточки доступа для раздачи слушателям (не коммитить!)
resource "local_sensitive_file" "access" {
  filename = "${path.module}/out/access.csv"
  content = join("\n", concat(
    ["student;ssh;password;workstation_ip;nodes;lab_resource_group"],
    [for s, m in module.student :
    "${s};ssh ${var.admin_username}@${m.workstation_public_ip};${m.password};${m.workstation_public_ip};${join(",", m.node_private_ips)};${m.lab_resource_group}"]
  ))
}
