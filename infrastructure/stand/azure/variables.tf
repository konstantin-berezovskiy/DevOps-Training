variable "subscription_id" {
  description = "ID подписки Azure, в которой разворачивается стенд"
  type        = string
}

variable "stands" {
  description = "Стенды: логин (латиница, цифры, до 10 символов) => регион и доступ. Пример — ../stands.example.tfvars.json"
  type = map(object({
    location             = string
    allowed_source_cidrs = optional(list(string))     # по умолчанию общий allowed_source_cidrs
    quiz_source_cidrs    = optional(list(string), []) # кому открыть только порт 8002 (итоговый тест)
  }))
  validation {
    condition     = alltrue([for s in keys(var.stands) : can(regex("^[a-z0-9]{1,10}$", s))])
    error_message = "Логины: только строчные латинские буквы и цифры, до 10 символов."
  }
}

variable "web_ports" {
  description = "Порты приложений и веб-интерфейсов обоих курсов"
  type        = list(string)
  default     = ["80", "8080", "5000", "5106", "5200", "3000", "5601", "8000", "8001", "8002", "8003", "8929", "9090", "9093", "18080", "20001"]
}

variable "advanced" {
  description = "Ставить инструменты углублённого курса (scripts/install-advanced.sh)"
  type        = bool
  default     = true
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
  default     = "1430"
}

variable "shutdown_timezone" {
  description = "Часовой пояс автоотключения (Windows time zone id)"
  type        = string
  default     = "UTC"
}

variable "tags" {
  type    = map(string)
  default = { course = "devops-basic" }
}
