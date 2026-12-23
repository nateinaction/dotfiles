# Dotfiles Repo Guide

Chezmoi-managed dotfiles with Nix-managed dev tooling (`flake.nix`) and per-user CLI packages (`dot_config/user-packages/flake.nix`).

## Verify and format

Run the full check suite (matches CI 1:1) before finishing any change:

```sh
nix run .#check
```

Auto-format Nix, TOML, and Python files in place:

```sh
nix fmt
```

Iterate on a single check during edits (`SYS=$(nix eval --impure --raw --expr builtins.currentSystem)`):

- `nix build --print-build-logs ".#checks.$SYS.pre-commit"` (static linters, format checks, workflow lint)
- `nix build --print-build-logs ".#checks.$SYS.templates"` (chezmoi render + post-render syntax checks)
- `nix build --print-build-logs ".#checks.$SYS.invariants"` (repo guardrails)
- `nix build --print-build-logs ".#checks.$SYS.tests"` (unit tests in `tests/test_*.py`)
- `nix run .#check-user-packages` (eval `dot_config/user-packages` `.drvPath` across the matrix)

## Target matrix

Templates, invariants, and `user-packages` target three machine profiles (defined in `tests/chezmoi_harness.py` and `tests/check_user_packages.sh`):

- Linux non-work (`x86_64-linux` / `aarch64-linux`, `work = false`)
- Darwin non-work (`aarch64-darwin`, `work = false`)
- Darwin work (`aarch64-darwin`, `work = true`, tested with both empty and populated optional `work_*` fields)

## Repo invariants

- List every non-dotfile root entry meant for repo tooling (docs, scripts, configs) in `.chezmoiignore` so `chezmoi apply` deploys only dotfiles into `~/`.
- Declare every `work_*` template variable in `.chezmoi.toml.tmpl`, and read optional keys via `get . "work_..."`.
- Keep `run_onchange_install-user-packages.sh.tmpl` hashing every file under `dot_config/user-packages/` (except `flatpaks.txt`, which `run_onchange_install-flatpaks.sh.tmpl` hashes).
- Keep `dot_config/user-packages/work.nix` optional: `dot_config/user-packages/flake.nix` imports it conditionally because personal machines skip it via `.chezmoiignore`.
- Keep all `checks.*` offline and hermetic; external downloads in `.chezmoiexternal.toml` are excluded during render tests.
