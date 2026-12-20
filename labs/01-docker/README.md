# Lab 01: Build and run a Docker container

## Objective

Build a small web image, run it locally, verify the page, inspect the container, and clean up all created resources.

## Starter commands

```powershell
Set-Location starter
docker build --tag devops-training-web:local .
docker run --detach --name devops-training-web --publish 8080:80 devops-training-web:local
Invoke-WebRequest http://localhost:8080
```

## Cleanup

```powershell
docker rm --force devops-training-web
docker image rm devops-training-web:local
```
