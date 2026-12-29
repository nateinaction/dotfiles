# Dotfiles Repo Guide

Standalone **Home Manager** flake managing cross-platform user dotfiles, packages, agent skills, KDE Plasma desktop settings, and native Firefox configuration across Linux (`stableOS`) and macOS.

## Verify and format

Run the full check suite (matches CI 1:1) before finishing any change:

```sh
nix run .#check
```

Auto-format Nix, TOML, and Python files in place:

```sh
nix fmt
```

Iterate on individual checks (`SYS=$(nix eval --impure --raw --expr builtins.currentSystem)`):

- `nix build --print-build-logs ".#checks.$SYS.pre-commit"` (static linters, format checks, workflow lint, fish syntax)
- `nix build --print-build-logs ".#checks.$SYS.tests"` (unit tests in `tests/test_*.py`)
- `nix flake check --no-build --all-systems` (validate flake schema across all systems)
- `nix run .#check-home-configs` (evaluate `.activationPackage.drvPath` across every `homeConfigurations.*` profile)

## Target matrix

`homeConfigurations` validates all target machine profiles offline:

- `linux-desktop` (`x86_64-linux`): `base` + `linux` (desktop, XDG, 1Password autostart, Butler Flatpak, Discord) + `kde` (`plasma-manager`, macOS-like layout/gestures) + native `firefox`
- `linux-headless` (`x86_64-linux`) and `linux-arm64` (`aarch64-linux`): `base` + headless `linux`
- `darwin` (`aarch64-darwin`): `base` + `darwin` (`mac-app-util`, `ollama-mlx`, `pinentry_mac`) + `firefox`
- `darwin-work` and `darwin-work-example` (`aarch64-darwin`): `darwin` + `dotfiles.work` (both empty defaults and populated example values)

## Repo invariants

- **Public repo stays employer-free:** never commit real employer GCP projects, `GOPRIVATE` patterns, Atlassian URLs, Jira project keys, or internal plugin repos. Define typed options with safe empty/example defaults in `modules/work.nix` and pass real values from a private `dotfiles-work` wrapper flake.
- **Plain config files first:** keep static tool configs under `config/` and reference them via `xdg.configFile` / `home.file`.
- **Self-mutating configs stay writable:** `~/.claude/settings.json` is deployed via a Home Manager activation copy (`install -m ...`) and KDE Plasma KConfig files are regenerated as writable files by `plasma-manager` (`overrideConfig = true`), never read-only `/nix/store` symlinks.
- **No secrets in `/nix/store`:** keep secrets fetched on demand via `with-secret` (`op read`).
- **Package source trust order:** prefer `nixpkgs` or SHA-256-pinned official `fetchurl` derivations (`packages/default.nix`) first; use verified Flathub (`nix-flatpak`) only where Linux sandboxing is desired; reserve macOS vendor installers / Homebrew Casks strictly for apps where `/nix/store` breaks Apple code signing, Touch ID, TCC, or Network Extensions.
- **Keep checks offline and hermetic:** `git add` any new file before running `nix flake check`.
