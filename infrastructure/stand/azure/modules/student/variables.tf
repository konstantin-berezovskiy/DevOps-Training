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
variable "workstation_script" { type = string }
variable "node_script" { type = string }
variable "instructor_key" {
  type    = string
  default = ""
}
