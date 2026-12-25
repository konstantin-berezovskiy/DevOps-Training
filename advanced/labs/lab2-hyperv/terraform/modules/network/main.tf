terraform {
  required_providers {
    docker = { source = "kreuzwerker/docker" }
  }
}

variable "name" { type = string }
variable "address_space" { type = string }
variable "tags" { type = map(string) }
variable "rules" {
  description = "Правила входа: имя -> порт шлюза, куда пересылать (адрес:порт), откуда разрешено (CIDR)"
  type = map(object({
    port   = number
    target = string
    source = string
  }))
}

resource "docker_network" "this" {
  name   = "${var.name}-net"
  driver = "bridge"

  ipam_config {
    subnet  = cidrsubnet(var.address_space, 8, 1)
    gateway = cidrhost(cidrsubnet(var.address_space, 8, 1), 1)
  }

  dynamic "labels" {
    for_each = var.tags
    content {
      label = labels.key
      value = labels.value
    }
  }
}

resource "docker_image" "nginx" {
  name         = "nginx:alpine"
  keep_locally = true
}

# Шлюз: единственный вход из сети стенда, аналог группы безопасности с правилами
resource "docker_container" "gateway" {
  name    = "${var.name}-gateway"
  image   = docker_image.nginx.image_id
  restart = "unless-stopped"

  memory      = 128
  memory_swap = 256 # задаём явно: иначе Docker сам выставит удвоенное значение и план покажет разницу

  networks_advanced {
    name = docker_network.this.id
  }

  # Динамический блок: по опубликованному порту на каждый элемент var.rules
  dynamic "ports" {
    for_each = var.rules
    content {
      internal = ports.value.port
      external = ports.value.port
    }
  }

  upload {
    file    = "/etc/nginx/conf.d/default.conf"
    content = templatefile("${path.module}/gateway.conf.tftpl", { rules = var.rules })
  }
}

output "network_id" { value = docker_network.this.id }
output "gateway_name" { value = docker_container.gateway.name }
