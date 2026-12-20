# DevOps Training

A multi-root VS Code workspace for developing a 40-hour foundational DevOps course and hands-on labs.

## Scope

- Docker and container fundamentals
- Kubernetes application deployment
- Ansible configuration automation
- Terraform infrastructure as code
- Azure DevOps and GitHub Actions CI/CD
- Integrated capstone project

## Workspace

Open `DevOps-Training.code-workspace` in VS Code. The workspace separates courseware, presentations, labs, infrastructure, automation, instructor resources, and shared assets while keeping everything in one Git repository.

## Content conventions

- Number modules and labs in delivery order.
- Keep learner starter files separate from instructor solutions.
- Store presentation source and reusable media separately.
- Never place credentials, Terraform state, generated presentations, or local environment files in Git.
- Run `pwsh -File automation/validate-workspace.ps1` before committing.

## Initial structure

| Path | Purpose |
| --- | --- |
| `courseware/` | Module notes, learning objectives, and assessments |
| `presentations/` | Presentation source and assets |
| `labs/` | Learner starter files and instructor solutions |
| `infrastructure/` | Shared Terraform, Ansible, and Kubernetes resources |
| `automation/` | Content and workspace validation scripts |
| `instructor/` | Delivery plans, setup guidance, and private-ready templates |
| `assets/` | Shared images and downloadable resources |
