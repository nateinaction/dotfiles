---
name: infrastructure
description: Infrastructure as code and Terraform rules (cloud choice, lockfiles, provider pins). Use when writing or reviewing Terraform or provisioning any cloud resource.
---

# Infrastructure

All infrastructure is code. GCP is the preferred cloud; use AWS or Azure for a
specific need. For GCP Cloud Build triggers, service accounts, or IAM, also load
`gcp-infra`.

## Terraform

- Commit `.terraform.lock.hcl` for every root module, with hashes for both CI
  and laptops:
  `terraform providers lock -platform=linux_amd64 -platform=darwin_arm64`.
  If `.gitignore` excludes `.terraform*`, add `!.terraform.lock.hcl`.
- A root declares every provider it uses in its own `required_providers`, pinned
  `~> X.Y.0` of the locked version. Shared modules keep a lower bound and an
  upper major bound, since roots consume them at different majors.
- CI runs `terraform init -input=false -lockfile=readonly`, so a drifted
  lockfile fails the build.
- Pin versions you have checked, not whatever is newest. Renovate can't bump
  `gcs::` module sources or open `>=` constraints.
- Remove Terraform for things that no longer exist, along with the jobs that run
  it.
