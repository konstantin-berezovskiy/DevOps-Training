module "student" {
  source   = "./modules/student"
  for_each = var.stands

  name                 = each.key
  subscription_id      = var.subscription_id
  prefix               = var.prefix
  location             = each.value.location
  admin_username       = var.admin_username
  workstation_size     = var.workstation_size
  node_size            = var.node_size
  node_count           = var.node_count
  allowed_source_cidrs = coalesce(each.value.allowed_source_cidrs, var.allowed_source_cidrs)
  quiz_source_cidrs    = each.value.quiz_source_cidrs
  web_ports            = var.web_ports
  shutdown_time        = var.shutdown_time
  shutdown_timezone    = var.shutdown_timezone
  tags                 = var.tags
  advanced             = var.advanced
  stand_dir            = abspath("${path.module}/..")
  instructor_keys      = [for f in fileset("${path.module}/../azcli/keys", "*.pub") : trimspace(file("${path.module}/../azcli/keys/${f}"))]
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
