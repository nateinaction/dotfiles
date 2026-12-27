# CI rules

- **Nix is the toolchain.** A job runs `nix build .#checks.<system>.<name>`,
  `nix flake check`, or `nix develop -c <cmd>`, so it matches a local run.
  One-off tools come from the locked nixpkgs:
  `nix shell --inputs-from . nixpkgs#<tool> -c <cmd>`.
- **Actions are pinned to a commit SHA** with the version in a comment. Renovate
  moves them.
- **Least privilege:** `contents: read` at the top; a job that needs more asks
  for it. `persist-credentials: false` on checkout unless the job pushes.
- **Every job has `timeout-minutes`.** Scope `push` to `main` so PR pushes do
  not run twice (only a security check that must scan un-PR'd branch pushes,
  like an encryption gate, runs on all `push` events). Superseded PR runs are
  cancelled; runs on `main` are not.
- **Keep `synchronize` on required PR-metadata workflows** (such as
  `pr-title.yaml`): when `main` requires that status check, dropping
  `synchronize` stalls merging on multi-commit PRs.
- **Match the runner to the job:** use `ubuntu-slim` for lightweight non-Nix
  jobs (shell, Python, `gh`, `jq` scripts under 15 minutes); keep
  `ubuntu-latest` or a self-hosted runner for Nix jobs.
- **PR data reaches a script through `env:`**, never `${{ }}` inside `run:`.
- **Release** runs only on `main`, after the checks it `needs`.
- **Docs-only PRs** may skip heavy jobs, never lint or the secret scan. A failed
  changed-files diff fails the job.
- **Slow checks** (new advisories, long fuzz, mutation testing, coverage) go in
  a scheduled `nightly.yaml` with `workflow_dispatch`.
