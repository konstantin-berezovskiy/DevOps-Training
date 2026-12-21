variable "resource_group_name" {
  description = "Группа ресурсов-песочница слушателя (export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP)"
  type        = string
}

variable "location" {
  description = "Регион сети ЛР 2; по умолчанию — регион группы ресурсов"
  type        = string
  default     = null
}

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
  description = "Откуда разрешены SSH и HTTP в сети ЛР 2 (внешний IP рабочей VM, /32)"
  type        = string
  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0))
    error_message = "Нужен CIDR, например 20.1.2.3/32."
  }
}

# Серверы — уже существующие узлы стенда. Terraform их не создаёт, а описывает:
# из этой карты строится инвентарь Ansible (группы = роли).
variable "servers" {
  description = "Серверы стенда: имя -> адрес и роли (группы Ansible)"
  type = map(object({
    address = string
    roles   = list(string)
  }))
  default = {
    node1 = { address = "10.10.1.11", roles = ["web", "lb"] }
    node2 = { address = "10.10.1.12", roles = ["web"] }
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
    error_message = "address — IPv4-адрес сервера, например 10.10.1.11."
  }
}

variable "ssh_user" {
  type    = string
  default = "student"
}

variable "web_port" {
  description = "Порт веб-серверов ЛР 2 (80 и 8080 на node1 занимает базовый курс)"
  type        = number
  default     = 8081
}

variable "lb_port" {
  description = "Порт балансировщика"
  type        = number
  default     = 8082
}

variable "run_ansible" {
  description = "Запустить Ansible после изменения инвентаря (задание 3)"
  type        = bool
  default     = false
}

variable "tags" {
  type    = map(string)
  default = { course = "devops-advanced", lab = "lab2" }
}
