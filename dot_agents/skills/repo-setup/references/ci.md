# CI rules

- **Nix is the toolchain.** A job runs `nix build .#checks.<system>.<name>`,
  `nix flake check`, or `nix develop -c <cmd>`, so it matches a local run.
  One-off tools come from the locked nixpkgs:
  `nix shell --inputs-from . nixpkgs#<tool> -c <cmd>`.
- **Actions are pinned to a commit SHA** with the version in a comment. Renovate
  moves them.
- **Least privilege:** `contents: read` at the top; a job that needs more asks
  for it. `persist-credentials: false` on checkout unless the job pushes.
- **Every job has `timeout-minutes`.** Superseded PR runs are cancelled; runs on
  `main` are not.
- **PR data reaches a script through `env:`**, never `${{ }}` inside `run:`.
- **Release** runs only on `main`, after the checks it `needs`.
- **Docs-only PRs** may skip heavy jobs, never lint or the secret scan. A failed
  changed-files diff fails the job.
- **Slow checks** (new advisories, long fuzz, mutation testing, coverage) go in
  a scheduled `nightly.yaml` with `workflow_dispatch`.
