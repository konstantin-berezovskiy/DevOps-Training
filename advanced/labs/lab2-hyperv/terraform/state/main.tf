# Задание 4: хранилище удалённого состояния ЛР 2 — PostgreSQL в контейнере на рабочей VM.
#   cd state && tofu init && tofu apply
# Создаёт файл ../state.hcl с параметрами backend (backend не может использовать ресурсы).
terraform {
  required_providers {
    docker = { source = "kreuzwerker/docker", version = "~> 4.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
    local  = { source = "hashicorp/local", version = "~> 2.5" }
  }
}

provider "docker" {}

variable "port" {
  description = "Порт PostgreSQL на рабочей VM (только 127.0.0.1)"
  type        = number
  default     = 5433
}

resource "random_password" "db" {
  length  = 24
  special = false
}

resource "docker_volume" "state" {
  name = "lab2-tfstate"
}

resource "docker_image" "postgres" {
  name         = "postgres:17-alpine"
  keep_locally = true
}

resource "docker_container" "state" {
  name    = "lab2-tfstate"
  image   = docker_image.postgres.image_id
  restart = "unless-stopped"
  env     = ["POSTGRES_USER=tfstate", "POSTGRES_DB=tfstate", "POSTGRES_PASSWORD=${random_password.db.result}"]

  volumes {
    volume_name    = docker_volume.state.name
    container_path = "/var/lib/postgresql/data"
  }

  ports {
    internal = 5432
    external = var.port
    ip       = "127.0.0.1"
  }

  # apply ждёт, пока база начнёт принимать подключения по сети
  healthcheck {
    test     = ["CMD", "pg_isready", "-h", "127.0.0.1", "-U", "tfstate"]
    interval = "2s"
    timeout  = "2s"
    retries  = 30
  }
  wait         = true
  wait_timeout = 90
}

resource "local_sensitive_file" "backend" {
  filename        = "${path.module}/../state.hcl"
  file_permission = "0600"
  content         = <<-EOT
    conn_str = "postgres://tfstate:${random_password.db.result}@127.0.0.1:${var.port}/tfstate?sslmode=disable"
  EOT
}

output "container" { value = docker_container.state.name }
