{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  customPkgs = import ../packages { inherit pkgs; };
in
{
  imports = [
    inputs.mac-app-util.homeManagerModules.default
  ];

  # Keep macOS CLI/GUI packages Nix-first; mac-app-util exposes Nix .app bundles
  # in ~/Applications for Spotlight/Launchpad without bash glue.
  home = {
    packages = [
      pkgs.coreutils
      pkgs.pinentry_mac
      customPkgs.ollama-mlx
    ]
    ++ lib.optionals config.dotfiles.gui.enable [
      pkgs.grandperspective
      pkgs.vscode
      pkgs.zed-editor
    ]
    ++ lib.optionals (config.dotfiles.gui.enable && !config.dotfiles.work.enable) [
      pkgs.android-studio
      pkgs.arduino-ide
      pkgs.audacity
      pkgs.libreoffice-bin
      pkgs.vlc-bin
    ];

    # Hand off interactive macOS zsh sessions to Nix-provided fish so the OS
    # login shell remains a base-OS binary that can never lock you out.
    file = {
      ".zshrc".text = ''
        if [[ $- == *i* && -z "$FISH_LAUNCHED" && -x "${pkgs.fish}/bin/fish" ]]; then
            export FISH_LAUNCHED=1
            exec "${pkgs.fish}/bin/fish"
        fi

        alias jq="jaq"

        if [[ -d "/Applications/Docker.app/Contents/Resources/bin" ]]; then
            export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"
        fi
      '';

      # Non-interactive zsh (used by coding-agent command runners) reads ~/.zshenv,
      # not ~/.zshrc or fish conf.d. Prepend ~/.local/share/nix-first-bin ahead of
      # /usr/bin (and deduplicate) so Nix git wins over Apple's xcrun shim in every repo.
      ".zshenv".text = ''
        if [[ -d "$HOME/.local/share/nix-first-bin" ]]; then
            typeset -U path
            path=("$HOME/.local/share/nix-first-bin" $path)
        fi
      '';

      # Expose Nix git ahead of /usr/bin/git while keeping the rest of
      # ~/.nix-profile/bin after macOS BSD userland (wired by nix.env.fish and .zshenv).
      ".local/share/nix-first-bin/git".source = "${pkgs.git}/bin/git";
    };
  };

  xdg.configFile = {
    "fish/conf.d/nix.env.fish".source = ../config/fish/conf.d/nix.env.fish;

    "fish/conf.d/homebrew.env.fish".text = ''
      # Homebrew (macOS escape hatch for signed/privileged GUI casks)
      if test -d /opt/homebrew/bin
          set -gx PATH $PATH /opt/homebrew/bin
      end
      if test -d /opt/homebrew/sbin
          set -gx PATH $PATH /opt/homebrew/sbin
      end
    '';

    "fish/conf.d/cpp.env.fish".text = ''
      # C++ (Homebrew LLVM when present)
      if test -d /opt/homebrew/opt/llvm/bin
          set -gx PATH $PATH /opt/homebrew/opt/llvm/bin
      end
    '';

    "fish/conf.d/docker.env.fish".text = ''
      # Docker Desktop credential helpers
      if test -d /Applications/Docker.app/Contents/Resources/bin
          set -gx PATH $PATH /Applications/Docker.app/Contents/Resources/bin
      end
    '';

    "fish/conf.d/embedded.env.fish".text = ''
      # Embedded ARM cross-compilation (rp2040)
      if test -d /Applications/ARM/bin
          set -gx PATH $PATH /Applications/ARM/bin
      end
    '';

    "fish/conf.d/gnu_utils.env.fish".text = ''
      # GNU grep on macOS when installed via Homebrew
      if test -d /opt/homebrew/opt/grep/libexec/gnubin
          set -gx PATH $PATH /opt/homebrew/opt/grep/libexec/gnubin
      end
    '';
  };
}
