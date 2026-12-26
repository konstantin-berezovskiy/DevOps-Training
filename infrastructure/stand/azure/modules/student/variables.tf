variable "name" { type = string }
variable "prefix" { type = string }
variable "location" { type = string }
variable "admin_username" { type = string }
variable "workstation_size" { type = string }
variable "node_size" { type = string }
variable "node_count" { type = number }
variable "allowed_source_cidrs" { type = list(string) }
variable "shutdown_time" { type = string }
variable "shutdown_timezone" { type = string }
variable "tags" { type = map(string) }
variable "subscription_id" { type = string }
variable "web_ports" { type = list(string) }
variable "quiz_source_cidrs" { type = list(string) }
variable "advanced" { type = bool }
variable "instructor_keys" { type = list(string) }
variable "stand_dir" {
  description = "Каталог infrastructure/stand со scripts/ и cloud-init/"
  type        = string
}
