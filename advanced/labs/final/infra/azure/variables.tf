variable "workstation" {
  description = "Адрес рабочей VM: здесь работают шлюз и реестр GitLab"
  type        = string
  default     = "10.10.1.10"
}

# Серверы — существующие VM стенда. Код их не создаёт, а описывает: отсюда инвентарь Ansible и адреса шлюза
variable "servers" {
  description = "Узлы кластера: имя -> адрес и роль (control или worker)"
  type        = map(object({ address = string, role = string }))
  default = {
    node1 = { address = "10.10.1.11", role = "control" }
    node2 = { address = "10.10.1.12", role = "worker" }
  }
  validation {
    condition     = length([for s in values(var.servers) : s if s.role == "control"]) == 1
    error_message = "Нужен ровно один сервер с ролью control."
  }
  validation {
    condition     = alltrue([for s in values(var.servers) : contains(["control", "worker"], s.role) && can(cidrhost("${s.address}/32", 0))])
    error_message = "У сервера должны быть IPv4-адрес и роль control или worker."
  }
}

variable "routes" {
  description = "Маршруты шлюза: порт рабочей VM -> NodePort кластера"
  type        = map(object({ port = number, node_port = number }))
  default = {
    production = { port = 8000, node_port = 30080 }
    staging    = { port = 8001, node_port = 30081 }
    quiz       = { port = 8002, node_port = 30082 }
  }
}

variable "ssh_user" {
  type    = string
  default = "student"
}

variable "allowed_cidrs" {
  description = "Откуда разрешён вход на шлюз. Доступ снаружи уже ограничивает NSG стенда, поэтому по умолчанию — отовсюду"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "resource_group_name" {
  description = "Песочница слушателя (export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP)"
  type        = string
}

variable "admin_cidr" {
  description = "Откуда разрешён SSH в сеть итоговой работы: внешний IP рабочей VM, /32"
  type        = string
  validation {
    condition     = can(cidrhost(var.admin_cidr, 0))
    error_message = "Нужен CIDR, например 20.1.2.3/32."
  }
}

variable "tags" {
  type    = map(string)
  default = { course = "devops-advanced", lab = "final" }
}
