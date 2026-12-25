terraform {
  required_version = ">= 1.10"
  required_providers {
    docker = { source = "kreuzwerker/docker", version = "~> 4.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
    local  = { source = "hashicorp/local", version = "~> 2.5" }
    http   = { source = "hashicorp/http", version = "~> 3.4" }
  }
}

# Docker на рабочей VM играет роль облака: сеть и входной шлюз создаются через его API
provider "docker" {}
