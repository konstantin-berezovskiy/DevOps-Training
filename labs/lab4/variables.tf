variable "resource_group_name" {
  description = "Группа ресурсов-песочница слушателя (переменная окружения LAB_RESOURCE_GROUP)"
  type        = string
}

variable "prefix" {
  description = "Префикс имён ресурсов"
  type        = string
  default     = "lab4"

  validation {
    condition     = can(regex("^[a-z0-9]{2,8}$", var.prefix))
    error_message = "Префикс: 2-8 строчных латинских букв или цифр."
  }
}

variable "address_space" {
  description = "Адресное пространство сети"
  type        = string
  default     = "10.40.0.0/16"
}

variable "allowed_cidr" {
  description = "Откуда разрешён доступ к VM по SSH и HTTP (внешний IP рабочей VM, /32)"
  type        = string
}

variable "vm_size" {
  description = "Размер VM"
  type        = string
  default     = "Standard_B2s"
}

variable "admin_username" {
  type    = string
  default = "azureuser"
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "tags" {
  type = map(string)
  default = {
    course = "devops-basic"
    lab    = "lab4"
  }
}
