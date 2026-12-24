---
name: nix-flake
description: Writing and maintaining a repo's flake.nix (dev shell, git hooks, checks, packages, direnv). Use when creating or editing a flake, adding a tool or hook to a repo, or debugging a nix build, check, or dev shell.
---

# Repo flakes

## New flake

Copy [assets/flake.nix](assets/flake.nix) and [assets/dot_envrc](assets/dot_envrc)
(as `.envrc`), set the description, and add `.direnv/`, `result*`, and
`.pre-commit-config.yaml` to `.gitignore`. Then `git add` and
`nix flake check`.

## Rules

- **Hooks are defined once**, in `hooksFor`. The dev shell installs them and
  `checks.pre-commit` runs the same set in CI. `.pre-commit-config.yaml` is
  generated.
- A hook that reads git state (branch, staged diff, commit message) goes in
  `gitOnly`: the check sandbox has no repository.
- **A hook's tool comes from the flake**, the same package the dev shell has.
- **nixpkgs:** `nixos-unstable`, or the current release branch when the flake
  builds a NixOS host. Other inputs follow it where they have a `nixpkgs` input.
- **Systems:** `x86_64-linux`, `aarch64-linux`, `aarch64-darwin`.
- **Build sources are an explicit `lib.fileset`**, so editing docs rebuilds
  nothing.
- **A tool nixpkgs lacks** is a derivation here: `fetchurl` a pinned release
  with its hash. Nothing installs itself at shell entry.
- **CI may use a smaller `devShells.ci`** once the default shell is slow to
  fetch.

## Traps

- Flakes see only tracked files: `git add` new ones before building.
- The `main` guard also blocks a new repo's first commit:
  `SKIP=no-commit-to-branch git commit` for that one.
- `--all-systems --no-build` evaluates the systems this machine can't build.
