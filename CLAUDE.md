# Project: AWS + Kubernetes Security Portfolio

## Stack & Compliance
- IaC: Terraform (pinned versions, S3 encrypted remote state, least-privilege IAM)
- Containers: Minimal multi-stage Dockerfiles (non-root user, no secrets in layers)
- Orchestration: Kubernetes (Amazon EKS for short demo-and-destroy windows)
- Frameworks: Map implemented controls to NIST SP 800-53 Rev. 5 and NIST SP 800-171 / CMMC Level 2

## Security & OPSEC Guardrails
- Never hardcode AWS access keys, tokens, passwords, or `.env` values in code or Git history.
- Never include personal PII (home address, phone number, DOB) or real corporate data/internal hostnames in public files.
- Use RFC 5737 documentation IPs (e.g., `192.0.2.0/24`) for any example configs or architecture docs.
- Never use `AdministratorAccess`, `PowerUserAccess`, or wildcard `*` IAM actions/resources unless explicitly approved.
- Run all containers as a non-root user with explicit CPU/memory limits and a read-only root filesystem where feasible.
- FastAPI/App: Disable debug mode in container configs; never expose stack traces or internal environment variables on public endpoints.
- Kubernetes: Include explicit CPU/memory limits, liveness/readiness probes pointing to `/health`, and non-root `securityContext` on all Deployments.
- Git Hygiene: Ensure `.gitignore` excludes `.terraform/`, `*.tfstate*`, `.env`, `__pycache__/`, and `venv/` before committing.

## Cost Guardrails
- Always flag ongoing hourly/monthly cost impacts before proposing NAT Gateways, Application Load Balancers, Public IPv4 addresses, or persistent EKS clusters.
- Default to a demo-and-destroy workflow: every AWS deployment step must include the corresponding teardown command (`terraform destroy`).

## Change Control & Workflow
- Stay in Plan or Manual mode: show diffs and wait for approval before modifying IAM policies, Terraform configs, or Kubernetes manifests.
- Never run `terraform apply`, `terraform destroy`, or AWS CLI mutating commands automatically without explicit confirmation.
- Verify Terraform changes with `terraform fmt -check` and `terraform validate` before proposing apply.
