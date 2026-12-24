variable "prefix" {
  description = "Префикс имён ресурсов"
  type        = string
  default     = "lab2"
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,7}$", var.prefix))
    error_message = "Префикс: 2-8 строчных латинских букв или цифр, первая — буква."
  }
}

variable "allowed_cidr" {
  description = "Откуда разрешён вход на шлюз (сеть LabNAT)"
  type        = string
  default     = "192.168.56.0/24"
  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0))
    error_message = "Нужен CIDR, например 192.168.56.0/24."
  }
}

variable "workstation_address" {
  description = "Адрес рабочей VM: на нём слушает шлюз"
  type        = string
  default     = "192.168.56.10"
}

# Серверы — уже существующие VM Hyper-V. Terraform их не создаёт, а описывает:
# из этой карты строятся инвентарь Ansible (группы = роли) и правила шлюза.
variable "servers" {
  description = "Серверы стенда: имя -> адрес и роли (группы Ansible)"
  type = map(object({
    address = string
    roles   = list(string)
  }))
  default = {
    node1 = { address = "192.168.56.11", roles = ["web", "lb"] }
    node2 = { address = "192.168.56.12", roles = ["web"] }
  }
  validation {
    condition     = alltrue([for s in values(var.servers) : alltrue([for r in s.roles : contains(["web", "lb", "db"], r)])])
    error_message = "Роли сервера: web, lb или db."
  }
  validation {
    condition     = length([for s in values(var.servers) : s if contains(s.roles, "lb")]) == 1
    error_message = "Роль lb должна быть ровно у одного сервера."
  }
  validation {
    condition     = alltrue([for s in values(var.servers) : can(cidrhost("${s.address}/32", 0))])
    error_message = "address — IPv4-адрес сервера, например 192.168.56.11."
  }
}

variable "ssh_user" {
  type    = string
  default = "student"
}

variable "web_port" {
  description = "Порт веб-серверов ЛР 2"
  type        = number
  default     = 8081
}

variable "lb_port" {
  description = "Порт балансировщика"
  type        = number
  default     = 8082
}

variable "gateway_port" {
  description = "Порт входного шлюза на рабочей VM; следующий порт — диагностический"
  type        = number
  default     = 8090
}

variable "run_ansible" {
  description = "Запустить Ansible после изменения инвентаря (задание 5)"
  type        = bool
  default     = false
}

variable "tags" {
  type    = map(string)
  default = { course = "devops-advanced", lab = "lab2" }
}
