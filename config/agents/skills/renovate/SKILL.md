---
name: renovate
description: Renovate dependency updates and auto-merge. Use when adding or changing Renovate or Dependabot config, or when update PRs fail to open or merge.
---

# Renovate

## Setup

1. The Renovate GitHub App must be installed on the repo; ask the user to.
2. Copy [assets/renovate.json](assets/renovate.json). It uses GitHub's
   auto-merge and holds major updates for a person.
3. Auto-merge needs "Allow auto-merge" on and required status checks on `main`,
   or updates merge untested (the `repo-setup` skill sets both). Where `main`
   requires code-owner review, update PRs wait for a person.
4. Validate: `nix shell nixpkgs#renovate -c renovate-config-validator --strict`.

## Rules

- One tool per ecosystem: whatever Dependabot covers, Renovate leaves alone.
- A repo with `.pre-commit-config.yaml` checked in needs
  `"pre-commit": { "enabled": true }`.
- A pin that moves in step with something outside the repo (a CLI matching a
  server's version) gets `automerge: false`.
- **Terraform:** one `groupName: "terraform"` so parallel plans don't fight over
  the state lock, and `automerge: false` for anything that changes live
  infrastructure. Fix or disable a bump that blocks the group.
- **Go:** group `golang`, `golang-minor` and `golangci/golangci-lint`; either
  one bumped alone breaks CI. Where `go.mod` pins the toolchain, disable the
  dockerfile manager for `golang` base images.
- **Rust:** define the toolchain in `flake.nix` via `rust-bin.stable.latest`
  rather than `rust-toolchain.toml`, so `rust-overlay` in `flake.lock` and the
  compiler update together in `lockFileMaintenance`.
- The hosted app can't read a private container registry without credentials.
