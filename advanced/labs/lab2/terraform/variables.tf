variable "resource_group_name" {
  description = "Группа ресурсов-песочница слушателя (export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP)"
  type        = string
}

variable "location" {
  description = "Регион для VM ЛР 2. Свой регион у каждой группы VM разрешён: квота vCPU считается по регионам"
  type        = string
  default     = "germanywestcentral"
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
  description = "Откуда разрешены SSH и HTTP (внешний IP рабочей VM, /32)"
  type        = string
  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0))
    error_message = "Нужен CIDR, например 20.1.2.3/32."
  }
}

variable "servers" {
  description = "Серверы: имя -> роль (группа Ansible) и размер"
  type = map(object({
    role = string
    size = optional(string, "Standard_B2ats_v2")
  }))
  default = {
    web1 = { role = "web" }
    web2 = { role = "web" }
    lb   = { role = "lb" }
  }
  validation {
    condition     = alltrue([for s in values(var.servers) : contains(["web", "lb", "db"], s.role)])
    error_message = "Роль сервера: web, lb или db."
  }
}

variable "admin_username" {
  type    = string
  default = "azureuser"
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "run_ansible" {
  description = "Запустить Ansible после создания VM (задание 5)"
  type        = bool
  default     = false
}

variable "tags" {
  type    = map(string)
  default = { course = "devops-advanced", lab = "lab2" }
}
