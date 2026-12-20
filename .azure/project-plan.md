# DevOps Training workspace plan

## Goal

Create a maintainable authoring workspace for a 40-academic-hour foundational DevOps course with courseware, slides, executable labs, infrastructure examples, and automated validation.

## Audience and outcomes

The initial audience is engineers beginning with DevOps. Learners will build containers, deploy applications to Kubernetes, automate configuration with Ansible, provision infrastructure with Terraform, and implement CI/CD with Azure DevOps and GitHub Actions.

## Repository design

Use one Git repository and a multi-root VS Code workspace. Each lab has `starter` and `solution` directories. Reusable platform resources remain under `infrastructure`. Instructor-only operational guidance remains under `instructor`; secrets must remain outside the repository.

## Delivery outline

1. Docker fundamentals and container lab
2. Kubernetes fundamentals and deployment lab
3. Ansible fundamentals and configuration lab
4. Terraform fundamentals and infrastructure lab
5. Azure DevOps and GitHub Actions pipelines
6. Capstone integrating containers, orchestration, configuration, infrastructure, and CI/CD

## Quality gates

- Validate required directories and workspace JSON.
- Check Markdown links and formatting when tooling is added.
- Validate Docker, Kubernetes, Ansible, and Terraform examples in targeted CI jobs.
- Keep solutions clearly separated from learner starter content.

## Deferred decisions

- Exact cloud subscription and lab-hosting model
- PowerPoint generation toolchain and corporate template
- Remote Git host and branch protection rules
- Detailed schedule, prerequisites, and assessment scoring
