{
  description = "Cross-platform standalone Home Manager dotfiles and user packages";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # azure-cli (work profile) occasionally breaks against nixpkgs-unstable's
    # python3Packages.fabric/invoke pin; keep this fallback pin until fixed upstream.
    nixpkgs-azure.url = "github:NixOS/nixpkgs/319e4cebef10cbb636c6ea392137b52ad105336a";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    mac-app-util = {
      url = "github:hraban/mac-app-util";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-flatpak.url = "github:gmodena/nix-flatpak";

    # Pinned to a specific commit so unreviewed upstream edits are never
    # auto-pulled into agent instructions; bump intentionally after review.
    mattpocock-skills = {
      url = "github:mattpocock/skills/6634aff3416b6cd9cc6ac825ab68349096ff35eb";
      flake = false;
    };
  };

  outputs =
    inputs@{
      nixpkgs,
      home-manager,
      git-hooks,
      ...
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          # User tools (claude-code, antigravity, obsidian, discord, grok) are unfree.
          config.allowUnfree = true;
        };

      mkHome =
        {
          system,
          username ? "ngay",
          homeDirectory ? (
            if nixpkgs.lib.hasSuffix "darwin" system then "/Users/${username}" else "/home/${username}"
          ),
          modules,
        }:
        home-manager.lib.homeManagerConfiguration {
          pkgs = pkgsFor system;
          extraSpecialArgs = {
            inherit inputs;
          };
          modules = [
            {
              home = {
                inherit username homeDirectory;
              };
            }
          ]
          ++ modules;
        };

      # Single hook definition shared between the local dev shell (git hooks)
      # and CI (`checks.<system>.pre-commit`).
      hooksFor =
        pkgs:
        { withGit }:
        let
          shared = {
            trim-trailing-whitespace = {
              enable = true;
              stages = [ "pre-commit" ];
            };
            end-of-file-fixer.enable = true;
            check-yaml.enable = true;
            check-json.enable = true;
            check-toml.enable = true;
            check-merge-conflicts.enable = true;
            detect-private-keys.enable = true;
            mixed-line-endings.enable = true;
            check-added-large-files = {
              enable = true;
              stages = [ "pre-commit" ];
            };
            check-case-conflicts.enable = true;
            check-symlinks.enable = true;
            destroyed-symlinks = {
              enable = true;
              name = "detect destroyed symlinks";
              entry = "${pkgs.python3Packages.pre-commit-hooks}/bin/destroyed-symlinks";
              types = [ "file" ];
            };
            shellcheck = {
              enable = true;
              excludes = [ "^\\.envrc$" ];
            };
            actionlint.enable = true;
            zizmor = {
              enable = true;
              args = [ "--offline" ];
            };
            nixfmt.enable = true;
            statix.enable = true;
            deadnix.enable = true;
            taplo.enable = true;
            typos.enable = true;
            ruff.enable = true;
            ruff-format.enable = true;
            rumdl = {
              enable = true;
              name = "rumdl";
              entry = "${pkgs.rumdl}/bin/rumdl check --no-cache";
              types = [ "markdown" ];
            };
            lint-fish = {
              enable = true;
              name = "Check fish config syntax";
              entry = "${pkgs.fish}/bin/fish --no-execute";
              files = "\\.fish$";
            };
          };
          gitOnly = {
            gitleaks.enable = true;
          };
        in
        git-hooks.lib.${pkgs.stdenv.hostPlatform.system}.run {
          src = ./.;
          default_stages = [ "pre-commit" ];
          hooks = shared // nixpkgs.lib.optionalAttrs withGit gitOnly;
        };

      homeModules = {
        default = ./modules;
        base = ./modules;
        linux = ./modules/linux.nix;
        cosmic = ./modules/cosmic.nix;
        darwin = ./modules/darwin.nix;
        firefox = ./modules/firefox.nix;
        chromium = ./modules/chromium.nix;
        updates = ./modules/updates.nix;
        work = ./modules/work.nix;
        linux-desktop = ./modules/profiles/linux-desktop.nix;
        linux-headless = ./modules/profiles/linux-headless.nix;
        darwin-personal = ./modules/profiles/darwin.nix;
        darwin-work = ./modules/profiles/darwin-work.nix;
      };

      homeConfigs = {
        linux-desktop = mkHome {
          system = "x86_64-linux";
          modules = [
            ./modules/profiles/linux-desktop.nix
            { dotfiles.updates.flake = "github:nateinaction/dotfiles#linux-desktop"; }
          ];
        };
        linux-headless = mkHome {
          system = "x86_64-linux";
          modules = [
            ./modules/profiles/linux-headless.nix
            { dotfiles.updates.flake = "github:nateinaction/dotfiles#linux-headless"; }
          ];
        };
        linux-arm64 = mkHome {
          system = "aarch64-linux";
          modules = [
            ./modules/profiles/linux-headless.nix
            { dotfiles.updates.flake = "github:nateinaction/dotfiles#linux-arm64"; }
          ];
        };
        darwin = mkHome {
          system = "aarch64-darwin";
          username = "nate";
          modules = [
            ./modules/profiles/darwin.nix
            { dotfiles.updates.flake = "github:nateinaction/dotfiles#darwin"; }
          ];
        };
        darwin-work = mkHome {
          system = "aarch64-darwin";
          modules = [ ./modules/profiles/darwin-work.nix ];
        };
        # Exercises all populated dotfiles.work.* code paths in CI without
        # storing real employer values in this public repository.
        darwin-work-example = mkHome {
          system = "aarch64-darwin";
          modules = [
            ./modules/profiles/darwin-work.nix
            {
              dotfiles = {
                updates.flake = "github:example-org/dotfiles-work#work";
                work = {
                  gcpProject = "example-gcp-project";
                  goprivate = "github.com/example-org/*";
                  atlassianSite = "https://example.atlassian.net";
                  jiraProject = "EX";
                  claudeMarketplaceName = "example-market";
                  claudeMarketplaceRepo = "example-org/claude-plugins";
                  claudePlugins = [ "example-plugin@example-market" ];
                };
              };
            }
          ];
        };
      };

      checkConfigsApp =
        pkgs:
        pkgs.writeShellApplication {
          name = "check-home-configs";
          runtimeInputs = [
            pkgs.jaq
            pkgs.nix
          ];
          text = ''
            set -euo pipefail
            for name in $(nix eval --json .#homeConfigurations --apply builtins.attrNames | jaq -r '.[]'); do
              printf '%s: ' "$name"
              nix eval --raw ".#homeConfigurations.$name.activationPackage.drvPath"
              echo ""
            done
          '';
        };
    in
    {
      homeManagerModules = homeModules;
      homeConfigurations = homeConfigs;

      packages = nixpkgs.lib.genAttrs systems (system: import ./packages { pkgs = pkgsFor system; });

      checks = forAll (pkgs: {
        pre-commit = hooksFor pkgs { withGit = false; };

        tests =
          pkgs.runCommand "check-tests"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.jaq
                pkgs.python3
              ];
            }
            ''
              PYTHONPATH=${./.}/tests python3 -m unittest discover -s ${./.}/tests -p 'test_*.py' -v
              touch "$out"
            '';
      });

      formatter = forAll (
        pkgs:
        pkgs.writeShellApplication {
          name = "dotfiles-fmt";
          runtimeInputs = [
            pkgs.findutils
            pkgs.nixfmt
            pkgs.ruff
            pkgs.taplo
          ];
          text = ''
            find . \
              \( -path ./.git -o -path ./.direnv \) -prune -o \
              -type f -name '*.nix' -print0 | xargs -0 -r nixfmt
            find . \
              \( -path ./.git -o -path ./.direnv \) -prune -o \
              -type f -name '*.toml' -print0 | xargs -0 -r taplo fmt
            find . \
              \( -path ./.git -o -path ./.direnv \) -prune -o \
              -type f -name '*.py' -print0 | xargs -0 -r ruff format
            find . \
              \( -path ./.git -o -path ./.direnv \) -prune -o \
              -type f -name '*.py' -print0 | xargs -0 -r ruff check --fix
          '';
        }
      );

      apps = forAll (pkgs: {
        check-home-configs = {
          type = "app";
          program = "${checkConfigsApp pkgs}/bin/check-home-configs";
          meta.description = "Evaluate activationPackage.drvPath for every homeConfiguration";
        };
        check = {
          type = "app";
          program = "${
            pkgs.writeShellApplication {
              name = "check-all";
              runtimeInputs = [
                (checkConfigsApp pkgs)
                pkgs.nix
              ];
              text = ''
                nix flake check --print-build-logs
                check-home-configs
              '';
            }
          }/bin/check-all";
          meta.description = "Run all flake checks and evaluate every homeConfiguration";
        };
      });

      devShells = forAll (
        pkgs:
        let
          hooks = hooksFor pkgs { withGit = true; };
        in
        {
          default = pkgs.mkShell {
            packages = hooks.enabledPackages ++ [
              pkgs.fish
              pkgs.gitleaks
              pkgs.home-manager
              pkgs.jaq
              pkgs.python3
              pkgs.ruff
              pkgs.shellcheck
              pkgs.zsh
            ];

            shellHook = ''
              if [ -z "''${CI:-}" ]; then
                ${hooks.shellHook}
              fi
            '';
          };
        }
      );
    };
}
