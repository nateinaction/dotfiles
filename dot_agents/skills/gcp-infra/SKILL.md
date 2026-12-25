---
name: gcp-infra
description: GCP service accounts, IAM, and Cloud Build triggers. Use when granting IAM roles, creating service accounts, or creating or changing Cloud Build config or triggers.
---

# Cloud Build service accounts

Every Cloud Build trigger must run as an explicitly configured, least-privilege
service account. Never rely on a project's legacy default Cloud Build service
account or a broad catch-all build account.

Maintain an inventory of Cloud Build service accounts, their host projects,
Terraform locations, and per-account IAM grants alongside your infrastructure
code, and keep it updated whenever you add or change permissions.

## Choosing a service account

Apply the principle of least privilege when assigning a service account to a
repository's triggers:

- **Reuse a shared role-based account** for repositories with standard,
  low-privilege build patterns (for example: read-only test/lint CI, container
  image builds, or CLI binary uploads). Check your inventory to see if an
  existing shared tier matches your repo's exact needs.
- **Create a dedicated repository account** when triggers deploy applications,
  run Terraform, manage Kubernetes clusters or Cloud Functions, or require
  write/admin access to project-specific resources.
- **Separate PR `plan` from `main` `apply`:** For infrastructure repositories,
  use a read-only service account on pull-request triggers and restrict the
  write/apply service account to protected-branch (`main` / release tag)
  triggers so unreviewed PR changes cannot exercise write permissions.
- **Keep accounts in the trigger's GCP project:** Cross-project service account
  attachment is often blocked by org policy
  (`constraints/iam.disableCrossProjectServiceAccountUsage`). Provision the
  service account in the same GCP project where the Cloud Build triggers live,
  and grant any cross-project IAM permissions it needs via Terraform.

## Scoping IAM permissions

- **Start from zero:** Only grant roles directly required by the steps in the
  repository's Cloud Build YAML files (and any Terraform or scripts they
  invoke).
- **Prefer resource-level bindings** over project-wide grants wherever GCP
  supports them—for example, bind `roles/secretmanager.secretAccessor` on
  individual secrets, `roles/artifactregistry.writer` on specific repositories,
  and `roles/iam.serviceAccountUser` on specific runtime service accounts.
- **Avoid broad primitive or admin roles:** Do not grant `roles/owner`,
  `roles/editor`, or unconditioned `roles/resourcemanager.projectIamAdmin`. When
  Terraform must manage project-level IAM bindings, restrict
  `roles/resourcemanager.projectIamAdmin` with an IAM Condition using
  `api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([...])`
  (note GCP's 10-role limit per `hasOnly()` list; split across multiple
  conditional bindings if more than 10 roles are required).
- **Document every grant:** Whenever you add a new service account or permission
  in Terraform, document why each role is needed.

## Required trigger and workflow configuration

Custom user-specified Cloud Build service accounts have two mandatory setup
requirements that differ from the legacy default account:

1. **Explicit logging configuration:** Custom service accounts cannot use Cloud
   Build's legacy default logging mode. Every Cloud Build YAML file must set
   `options.logging: CLOUD_LOGGING_ONLY` (or specify an explicit user-owned
   `logsBucket`), and the service account must hold `roles/logging.logWriter` in
   the execution project:

   ```yaml
   options:
     logging: CLOUD_LOGGING_ONLY
   ```

2. **Full service account resource name in Terraform:** In trigger Terraform
   definitions, set `service_account` to the full GCP resource name—not the bare
   email address:

   ```hcl
   service_account = "projects/<project-id>/serviceAccounts/<sa-name>@<project-id>.iam.gserviceaccount.com"
   ```

   The identity that creates or updates the trigger must hold
   `roles/iam.serviceAccountUser` on the target service account. The project's
   Cloud Build service agent needs no extra grant while it holds its default
   `roles/cloudbuild.serviceAgent`; if that was removed, grant it
   `roles/iam.serviceAccountTokenCreator`.

## Safe rollout order

When migrating existing triggers or onboarding a new repository:

1. Create the service account and its least-privilege IAM bindings via Terraform.
2. Merge `options.logging: CLOUD_LOGGING_ONLY` (or `logsBucket`) into all Cloud
   Build workflow YAML files on `main` **before** switching triggers over, so
   builds do not fail on legacy logging once the custom account is attached.
3. Update and apply the trigger Terraform to set `service_account`.
4. Verify PR, `main`, and release triggers succeed without permission or logging
   errors.
