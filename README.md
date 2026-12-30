# dotfiles

Cross-platform standalone **Home Manager** flake managing user packages, dotfiles, agent skills, COSMIC desktop settings, and native Firefox across Linux ([`stableOS`](https://github.com/nateinaction/stableOS)) and macOS (including MDM-managed work MacBooks without `nix-darwin`).

## Usage

Apply a profile directly with standalone Home Manager:

```sh
# Linux desktop (stableOS / COSMIC)
home-manager switch --flake github:nateinaction/dotfiles#linux-desktop

# Linux headless / server
home-manager switch --flake github:nateinaction/dotfiles#linux-headless

# Personal macOS (Apple Silicon)
home-manager switch --flake github:nateinaction/dotfiles#darwin
```

### Private work wrapper flake (`dotfiles-work`)

This repository stays public by exposing a typed `dotfiles.work.*` Home Manager module with safe empty defaults. On work machines, a small private wrapper flake imports `nateinaction/dotfiles` and supplies employer values:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dotfiles.url = "github:nateinaction/dotfiles";
  };

  outputs = { home-manager, dotfiles, ... }: {
    homeConfigurations.work = home-manager.lib.homeManagerConfiguration {
      pkgs = import dotfiles.inputs.nixpkgs {
        system = "aarch64-darwin";
        config.allowUnfree = true;
      };
      extraSpecialArgs = { inherit (dotfiles) inputs; };
      modules = [
        dotfiles.homeManagerModules.darwin-work
        {
          home = {
            username = "ngay";
            homeDirectory = "/Users/ngay";
          };
          dotfiles = {
            updates.flake = "github:my-org/dotfiles-work#work";
            work = {
              enable = true;
              gcpProject = "my-work-gcp-project";
              goprivate = "github.com/my-org/*";
              atlassianSite = "https://my-org.atlassian.net";
              jiraProject = "TEAM";
            };
          };
        }
      ];
    };
  };
}
```

## Automated updates

- **Repository dependencies (Renovate):** `renovate.json` matches [`stableOS`](https://github.com/nateinaction/stableOS) with a 3-day `minimumReleaseAge`, weekly `flake.lock` maintenance (`before 4am on sunday`), and CI-gated automerge for non-major updates.
- **Host-side updates (`modules/updates.nix`):** in-repo profiles run weekly `home-manager switch --flake <ref> --refresh` (systemd user timer on Linux, `launchd` agent on macOS) along with weekly generation expiry (`-14 days`) and Nix garbage collection (`--delete-older-than 14d`). Shared modules leave `dotfiles.updates.flake = null` so downstream wrapper flakes (like `dotfiles-work`) opt in to their own flake reference explicitly.

## Structure

- `flake.nix` / `flake.lock`: `homeManagerModules`, `homeConfigurations`, custom `packages`, `checks`, `formatter`, and `devShells`
- `modules/`: composable Home Manager modules (`default.nix` base, `updates.nix`, `work.nix`, `firefox.nix`, `chromium.nix`, `linux.nix`, `cosmic.nix`, `darwin.nix`, and `profiles/*`)
- `packages/default.nix`: SHA-256-pinned official upstream derivations (`opencode-v2`, `grok-build`, Darwin `ollama-mlx` and `chromium-darwin`)
- `config/`: plain static dotfiles, shell configs, and agent skills
- `tests/`: Python unit tests (`test_md2adf.py`, `test_scripts.py`)

## Verification

```sh
nix run .#check   # pre-commit + unit tests + evaluation of all homeConfigurations
nix fmt           # format .nix, .toml, and .py files
```
