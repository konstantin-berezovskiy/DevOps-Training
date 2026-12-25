terraform {
  required_version = ">= 1.10"
  required_providers {
    docker = { source = "kreuzwerker/docker", version = "~> 4.0" }
    local  = { source = "hashicorp/local", version = "~> 2.5" }
  }

  # Удалённое состояние в PostgreSQL: tofu init -backend-config=state.hcl (файл создаёт каталог state/)
  backend "pg" {}
}

provider "docker" {}
