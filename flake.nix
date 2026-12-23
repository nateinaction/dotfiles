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
    in
    {
      checks = forAll (pkgs: {
        pre-commit = hooksFor pkgs { withGit = false; };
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
