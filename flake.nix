{
  description = "chezmoi dotfiles development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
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

      # The repo's lint, format, and security hooks, defined once. The dev shell
      # installs them as git hooks and `checks.pre-commit` runs the same set over
      # the whole tree (CI and `nix flake check`). git-hooks.nix writes
      # `.pre-commit-config.yaml` (gitignored) and takes every tool from this
      # flake's locked nixpkgs, eliminating mutable upstream hook tags.
      #
      # Hooks that read git state (staged diff) cannot run inside the Nix build
      # sandbox for `checks.pre-commit`, so `withGit` enables them in the
      # installed git hook only (CI runs gitleaks over the commit range directly).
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
              excludes = [
                "^\\.envrc$"
                "\\.tmpl$"
              ];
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

      checkUserPackagesApp =
        pkgs:
        pkgs.writeShellApplication {
          name = "check-user-packages";
          runtimeInputs = [
            pkgs.bash
            pkgs.coreutils
          ];
          text = ''
            exec bash ${./tests/check_user_packages.sh} "$@"
          '';
        };

      checkAllApp =
        pkgs:
        pkgs.writeShellApplication {
          name = "check-all";
          runtimeInputs = [ (checkUserPackagesApp pkgs) ];
          text = ''
            nix --extra-experimental-features "nix-command flakes" flake check --print-build-logs
            check-user-packages "$@"
          '';
        };
    in
    {
      checks = forAll (pkgs: {
        pre-commit = hooksFor pkgs { withGit = false; };

        templates =
          pkgs.runCommand "check-templates"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.chezmoi
                pkgs.fish
                pkgs.python3
                pkgs.shellcheck
                pkgs.zsh
              ];
            }
            ''
              python3 ${./.}/tests/check_templates.py ${./.}
              touch "$out"
            '';

        invariants =
          pkgs.runCommand "check-invariants"
            {
              nativeBuildInputs = [
                pkgs.chezmoi
                pkgs.python3
              ];
            }
            ''
              python3 ${./.}/tests/check_invariants.py ${./.}
              touch "$out"
            '';

        tests =
          pkgs.runCommand "check-tests"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.chezmoi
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
        check-user-packages = {
          type = "app";
          program = "${checkUserPackagesApp pkgs}/bin/check-user-packages";
          meta.description = "Evaluate dot_config/user-packages across the target machine matrix";
        };
        check = {
          type = "app";
          program = "${checkAllApp pkgs}/bin/check-all";
          meta.description = "Run all flake checks and evaluate user-packages";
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
              pkgs.chezmoi
              pkgs.fish
              pkgs.gitleaks
              pkgs.jaq
              pkgs.python3
              pkgs.ruff
              pkgs.shellcheck
              pkgs.zsh
            ];

            # Installs the git hooks (and links .pre-commit-config.yaml) on entry;
            # CI runs the checks itself without mutating the runner's checkout.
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
