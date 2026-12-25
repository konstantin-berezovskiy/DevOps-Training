variable "workstation" {
  description = "Адрес рабочей VM: здесь работают шлюз и реестр GitLab"
  type        = string
  default     = "192.168.56.10"
}

variable "host_ip" {
  description = "Адрес машины, на которой запущен код. Значение задаёт env.sh (TF_VAR_host_ip)"
  type        = string
  validation {
    condition     = var.host_ip == var.workstation
    error_message = "Вариант Hyper-V запущен на другом стенде: адрес этой машины ${var.host_ip}, а нужен ${var.workstation}. На стенде Azure откройте описание final.md и каталог infra/azure."
  }
}

# Серверы — существующие VM стенда. Код их не создаёт, а описывает: отсюда инвентарь Ansible и адреса шлюза
variable "servers" {
  description = "Узлы кластера: имя -> адрес и роль (control или worker)"
  type        = map(object({ address = string, role = string }))
  default = {
    node1 = { address = "192.168.56.11", role = "control" }
    node2 = { address = "192.168.56.12", role = "worker" }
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
  description = "Откуда разрешён вход на шлюз (сеть LabNAT)"
  type        = list(string)
  default     = ["192.168.56.0/24"]
}
