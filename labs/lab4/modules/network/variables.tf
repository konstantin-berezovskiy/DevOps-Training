variable "name" {
  type = string
}
variable "resource_group_name" {
  type = string
}
variable "location" {
  type = string
}
variable "address_space" {
  type = string
}
variable "allowed_cidr" {
  type = string
}
variable "allowed_ports" {
  type    = list(number)
  default = [22]
}
variable "tags" {
  type    = map(string)
  default = {}
}
