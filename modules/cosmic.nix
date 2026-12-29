{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.cosmic;

  # COSMIC writes .ron files in place under ~/.config/cosmic/ whenever settings
  # change in the GUI. Seed/sync writable copies on activation rather than
  # read-only /nix/store symlinks (see stableOS ADR 0023).
  cosmicFiles = {
    "com.system76.CosmicComp/v1/xkb_config" = ''
      (
          rules: "",
          model: "pc105",
          layout: "us",
          variant: "",
          options: Some(",caps:escape"),
          repeat_delay: 600,
          repeat_rate: 25,
      )
    '';

    "com.system76.CosmicComp/v1/autotile" = "false\n";

    "com.system76.CosmicComp/v1/workspaces" = ''
      (
          workspace_mode: OutputBound,
          workspace_layout: Horizontal,
          action_on_typing: None,
          workspace_wraparound: false,
      )
    '';

    "com.system76.CosmicComp/v1/input_touchpad" = ''
      (
          state: Enabled,
          acceleration: Some((
              profile: Some(Adaptive),
              speed: 0.3355239711497666,
          )),
          click_method: Some(Clickfinger),
          disable_while_typing: Some(true),
          scroll_config: Some((
              method: Some(TwoFinger),
              natural_scroll: Some(true),
              scroll_button: None,
              scroll_factor: None,
          )),
          tap_config: Some((
              enabled: true,
              button_map: Some(LeftRightMiddle),
              drag: true,
              drag_lock: false,
          )),
      )
    '';

    "com.system76.CosmicAppletTime/v1/military_time" = "true\n";
    "com.system76.CosmicAppletTime/v1/first_day_of_week" = "0\n";

    "com.system76.CosmicAppList/v1/favorites" = ''
      [
          "com.system76.CosmicFiles",
      ]
    '';

    "com.system76.CosmicPanel/v1/entries" = ''
      [
          "Panel",
          "Dock",
      ]
    '';

    "com.system76.CosmicPanel.Panel/v1/anchor" = "Top\n";
    "com.system76.CosmicPanel.Panel/v1/anchor_gap" = "false\n";
    "com.system76.CosmicPanel.Panel/v1/autohide" = "Never\n";
    "com.system76.CosmicPanel.Panel/v1/expand_to_edges" = "true\n";
    "com.system76.CosmicPanel.Panel/v1/plugins_wings" = ''
      Some(([
          "com.system76.CosmicPanelWorkspacesButton",
          "com.system76.CosmicPanelAppButton",
      ], [
          "com.system76.CosmicAppletStatusArea",
          "com.system76.CosmicAppletTiling",
          "com.system76.CosmicAppletAudio",
          "com.system76.CosmicAppletBluetooth",
          "com.system76.CosmicAppletNetwork",
          "com.system76.CosmicAppletBattery",
          "com.system76.CosmicAppletNotifications",
          "com.system76.CosmicAppletPower",
      ]))
    '';
    "com.system76.CosmicPanel.Panel/v1/size" = "XS\n";

    "com.system76.CosmicPanel.Dock/v1/anchor" = "Left\n";
    "com.system76.CosmicPanel.Dock/v1/anchor_gap" = "true\n";
    "com.system76.CosmicPanel.Dock/v1/autohide" = "OnOverlap\n";
    "com.system76.CosmicPanel.Dock/v1/expand_to_edges" = "false\n";
    "com.system76.CosmicPanel.Dock/v1/plugins_center" = ''
      Some([
          "com.system76.CosmicAppList",
          "com.system76.CosmicAppletMinimize",
      ])
    '';
    "com.system76.CosmicPanel.Dock/v1/size" = "L\n";

    "com.system76.CosmicSettings/v1/system_locales" = ''
      [
          "es_US.utf8",
          "en_US.utf8",
      ]
    '';

    # Overlay on COSMIC's default shortcuts: Spotlight-style launcher bindings
    # (Alt+Space / Super+Space) and Ctrl+Alt+T for the system default terminal
    # (wired to Alacritty by stableOS; Super+T is already bound by default).
    "com.system76.CosmicSettings.Shortcuts/v1/custom" = ''
      {
          (modifiers: [Alt], key: "space"): System(Launcher),
          (modifiers: [Super], key: "space"): System(Launcher),
          (modifiers: [Ctrl, Alt], key: "t"): System(Terminal),
      }
    '';

    "com.system76.CosmicTheme.Mode/v1/is_dark" = "true\n";
  };

  cosmicSeedDir = pkgs.runCommand "cosmic-seed-config" { } (
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        relPath: content:
        let
          src = pkgs.writeText (builtins.replaceStrings [ "/" ] [ "-" ] relPath) content;
        in
        ''
          mkdir -p "$out/$(dirname ${lib.escapeShellArg relPath})"
          cp ${src} "$out/${relPath}"
        ''
      ) cosmicFiles
    )
  );
in
{
  options.dotfiles.cosmic = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Seed writable COSMIC desktop settings (.ron files) and skip first-run wizard.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.activation.cosmicSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      cosmic_dir="${config.xdg.configHome}/cosmic"
      mkdir -p "$cosmic_dir"
      (
        cd ${cosmicSeedDir}
        find . -type f | while IFS= read -r rel; do
          rel="''${rel#./}"
          dest="$cosmic_dir/$rel"
          mkdir -p "$(dirname "$dest")"
          install -m 644 "${cosmicSeedDir}/$rel" "$dest"
        done
      )
      touch "${config.xdg.configHome}/cosmic-initial-setup-done"
    '';
  };
}
