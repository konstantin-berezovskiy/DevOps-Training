# Входной шлюз стенда: nginx на рабочей VM. Порт шлюза -> NodePort на всех узлах кластера.
terraform {
  required_providers {
    docker = { source = "kreuzwerker/docker" }
  }
}

variable "name" { type = string }
variable "nodes" {
  description = "Адреса узлов кластера: запросы распределяются между ними"
  type        = list(string)
}
variable "allowed_cidrs" {
  description = "Откуда разрешён вход"
  type        = list(string)
}
variable "routes" {
  description = "Имя -> порт шлюза и NodePort в кластере"
  type        = map(object({ port = number, node_port = number }))
}

locals {
  subnet = "10.60.1.0/24"
}

resource "docker_network" "this" {
  name = "${var.name}-net"
  ipam_config {
    subnet  = local.subnet
    gateway = cidrhost(local.subnet, 1)
  }
}

resource "docker_image" "nginx" {
  name         = "nginx:alpine"
  keep_locally = true
}

resource "docker_container" "gateway" {
  name        = "${var.name}-gateway"
  image       = docker_image.nginx.image_id
  restart     = "unless-stopped"
  memory      = 128
  memory_swap = 256

  networks_advanced {
    name = docker_network.this.id
  }

  # По опубликованному порту на каждый маршрут
  dynamic "ports" {
    for_each = var.routes
    content {
      internal = ports.value.port
      external = ports.value.port
    }
  }

  upload {
    file = "/etc/nginx/conf.d/default.conf"
    content = templatefile("${path.module}/gateway.conf.tftpl", {
      routes = var.routes
      nodes  = var.nodes
      allow  = concat(var.allowed_cidrs, [local.subnet]) # подсеть шлюза — запросы с самой рабочей VM
    })
  }
}

output "name" { value = docker_container.gateway.name }
