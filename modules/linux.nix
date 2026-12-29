{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.linux;
in
{
  imports = [
    inputs.nix-flatpak.homeManagerModules.nix-flatpak
  ];

  options.dotfiles.linux = {
    desktop.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable Linux desktop user integrations (XDG dirs/mimeApps, 1Password autostart, Discord, Signal, Butler Flatpak).";
    };

    flatpak.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable declarative user Flatpaks (Butler Home Assistant companion) and GTK/KDE theming overrides.";
    };
  };

  config = lib.mkMerge [
    {
      # On Linux (stableOS), intentionally omit GNU pkgs.coreutils so the user
      # profile does not shadow stableOS's uutils-coreutils-noprefix.
      # Keep podman Linux-only; macOS uses Homebrew podman-desktop for its signed VM hypervisor.
      home.packages = [
        pkgs.ollama
        pkgs.pinentry-curses
        pkgs.podman
      ];
    }

    (lib.mkIf cfg.desktop.enable {
      home.packages = [
        pkgs.signal-desktop
      ]
      ++ lib.optionals (pkgs.stdenv.hostPlatform.system == "x86_64-linux") [
        pkgs.discord
      ];

      # Autostart 1Password desktop app on login.
      xdg = {
        configFile."autostart/com.onepassword.OnePassword.desktop".text = ''
          [Desktop Entry]
          Type=Application
          Name=1Password
          Exec=1password --silent
          Terminal=false
          X-GNOME-Autostart-enabled=true
        '';

        userDirs = {
          enable = true;
          createDirectories = true;
          extraConfig = {
            XDG_PROJECTS_DIR = "${config.home.homeDirectory}/Projects";
          };
        };

        mimeApps = {
          enable = true;
          defaultApplications = {
            "x-scheme-handler/http" = [ "firefox.desktop" ];
            "x-scheme-handler/https" = [ "firefox.desktop" ];
            "text/html" = [ "firefox.desktop" ];
            "x-scheme-handler/claude-cli" = [ "claude-code-url-handler.desktop" ];
            "x-scheme-handler/sgnl" = [ "signal.desktop" ];
            "x-scheme-handler/signalcaptcha" = [ "signal.desktop" ];
          };
        };
      };

      services.flatpak = lib.mkIf cfg.flatpak.enable {
        enable = true;
        packages = [
          "com.cassidyjames.butler"
        ];
        overrides.global.Context.filesystems = [
          "xdg-config/gtk-3.0:ro"
          "xdg-config/gtk-4.0:ro"
          "xdg-config/kdeglobals:ro"
          "xdg-data/color-schemes:ro"
        ];
      };
    })
  ];
}
