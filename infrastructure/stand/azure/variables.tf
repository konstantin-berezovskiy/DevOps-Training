variable "subscription_id" {
  description = "ID подписки Azure, в которой разворачивается стенд"
  type        = string
}

variable "students" {
  description = "Логины слушателей (латиница, цифры, до 10 символов): [\"s01\", \"s02\", ...]"
  type        = list(string)
  validation {
    condition     = alltrue([for s in var.students : can(regex("^[a-z0-9]{1,10}$", s))])
    error_message = "Логины: только строчные латинские буквы и цифры, до 10 символов."
  }
}

variable "location" {
  description = "Регион Azure"
  type        = string
  default     = "westeurope"
}

variable "prefix" {
  description = "Префикс имён ресурсов"
  type        = string
  default     = "devops"
}

variable "admin_username" {
  description = "Имя пользователя на всех VM"
  type        = string
  default     = "student"
}

variable "workstation_size" {
  description = "Размер рабочей VM (Docker, Minikube, сборка .NET 11). Минимум 4 vCPU / 16 ГБ"
  type        = string
  default     = "Standard_D4s_v5"
}

variable "node_size" {
  description = "Размер управляемых узлов для Ansible"
  type        = string
  default     = "Standard_B2s"
}

variable "node_count" {
  description = "Число управляемых узлов на слушателя"
  type        = number
  default     = 2
}

variable "allowed_source_cidrs" {
  description = "Откуда разрешён вход на рабочие VM (IP учебного класса). [\"0.0.0.0/0\"] только для тестов"
  type        = list(string)
}

variable "shutdown_time" {
  description = "Время ежедневного автоотключения (HHMM), пустая строка отключает"
  type        = string
  default     = "1900"
}

variable "shutdown_timezone" {
  description = "Часовой пояс автоотключения (Windows time zone id)"
  type        = string
  default     = "Russian Standard Time"
}

variable "tags" {
  type    = map(string)
  default = { course = "devops-basic" }
}

variable "instructor_ssh_public_key" {
  description = "Открытый SSH-ключ преподавателя: добавляется на все рабочие VM (вход без пароля). Пусто — не добавлять"
  type        = string
  default     = ""
}
