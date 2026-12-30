{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.updates;

  homeManagerPackage = config.programs.home-manager.package;

  nixPackage =
    if config.nix.enable && config.nix.package != null then config.nix.package else pkgs.nix;

  mkDarwinUpgradeApps =
    flakeRef:
    let
      upgradeApp = pkgs.writeShellApplication {
        name = "dotfiles-auto-upgrade";
        runtimeInputs = [
          homeManagerPackage
          nixPackage
          pkgs.coreutils
          pkgs.git
        ];
        text = ''
          state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
          lock_dir="$state_dir/auto-upgrade.lock"
          mkdir -p "$state_dir"

          acquire_lock() {
            if mkdir "$lock_dir" 2>/dev/null; then
              printf '%s\n' "$$" > "$lock_dir/pid"
              return 0
            fi

            if [ -f "$lock_dir/pid" ]; then
              existing_pid="$(cat "$lock_dir/pid" 2>/dev/null || true)"
              if [ -n "$existing_pid" ] && kill -0 "$existing_pid" 2>/dev/null; then
                echo "dotfiles-auto-upgrade: already running (pid $existing_pid), skipping."
                return 1
              fi
            fi

            # Reclaim a stale lock left behind by an interrupted run.
            rm -rf "$lock_dir"
            mkdir "$lock_dir"
            printf '%s\n' "$$" > "$lock_dir/pid"
          }

          if ! acquire_lock; then
            exit 0
          fi

          cleanup() {
            rm -rf "$lock_dir"
          }
          trap cleanup EXIT

          printf 'dotfiles-auto-upgrade: starting %s (%s)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ${lib.escapeShellArg flakeRef}
          home-manager switch --flake ${lib.escapeShellArg flakeRef} --refresh
          printf 'dotfiles-auto-upgrade: finished %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        '';
      };

      # Detach the upgrade run so launchd sees the agent exit immediately.
      # Without this, Home Manager's setupLaunchAgents runs `launchctl bootout --wait`
      # on this agent whenever the plist changes (e.g. a cacert or home-manager bump),
      # which would kill or deadlock the in-flight switch.
      launchdLauncher = pkgs.writeShellApplication {
        name = "dotfiles-auto-upgrade-launch";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          log_dir="$HOME/Library/Logs"
          log_file="$log_dir/home-manager-auto-upgrade.log"
          mkdir -p "$log_dir"
          if [ -f "$log_file" ]; then
            mv -f "$log_file" "$log_file.prev"
          fi

          "${upgradeApp}/bin/dotfiles-auto-upgrade" </dev/null >"$log_file" 2>&1 &
        '';
      };
    in
    {
      inherit launchdLauncher;
    };
in
{
  options.dotfiles.updates = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable automatic Home Manager upgrades and weekly generation expiry / Nix garbage collection.";
    };

    flake = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Flake reference tracked by automatic Home Manager upgrades (e.g. github:nateinaction/dotfiles#darwin). Left null in shared modules so downstream wrapper flakes (such as dotfiles-work) do not accidentally switch onto upstream profiles.";
    };

    frequency = lib.mkOption {
      type = lib.types.str;
      default = "weekly";
      description = ''
        Schedule for automatic Home Manager upgrades (systemd OnCalendar on Linux,
        mapped to launchd StartCalendarInterval on macOS).
        ${lib.hm.darwin.intervalDocumentation}
      '';
    };

    expireAfter = lib.mkOption {
      type = lib.types.str;
      default = "-14 days";
      description = "Age threshold passed to home-manager expire-generations.";
    };

    gcOptions = lib.mkOption {
      type = lib.types.str;
      default = "--delete-older-than 14d";
      description = "Arguments passed to automatic weekly nix-collect-garbage.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.enable && cfg.flake != null) {
      assertions = [
        (lib.hm.darwin.assertInterval "dotfiles.updates.frequency" cfg.frequency pkgs)
      ];
    })

    # Linux: delegate to Home Manager's native systemd user timer (sets
    # X-SwitchMethod=keep-old so activation does not interrupt the running switch).
    (lib.mkIf (cfg.enable && cfg.flake != null && pkgs.stdenv.hostPlatform.isLinux) {
      services.home-manager.autoUpgrade = {
        enable = true;
        inherit (cfg) frequency;
        useFlake = true;
        flakeUrl = cfg.flake;
        flags = [ "--refresh" ];
      };
    })

    # macOS: Home Manager's services.home-manager.autoUpgrade is Linux-only, so
    # mirror its schedule with a launchd agent that detaches via AbandonProcessGroup.
    (lib.mkIf (cfg.enable && cfg.flake != null && pkgs.stdenv.hostPlatform.isDarwin) (
      let
        apps = mkDarwinUpgradeApps cfg.flake;
      in
      {
        launchd.agents.home-manager-auto-upgrade = {
          enable = true;
          config = {
            ProgramArguments = [ "${apps.launchdLauncher}/bin/dotfiles-auto-upgrade-launch" ];
            ProcessType = "Background";
            AbandonProcessGroup = true;
            StartCalendarInterval = lib.hm.darwin.mkCalendarInterval cfg.frequency;
            StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/home-manager-auto-upgrade-launcher.err.log";
          };
        };
      }
    ))

    (lib.mkIf cfg.enable {
      services.home-manager.autoExpire = {
        enable = true;
        frequency = "weekly";
        timestamp = cfg.expireAfter;
        store = {
          cleanup = true;
          options = cfg.gcOptions;
        };
      };

      # Ensure `nix` is on PATH when autoExpire runs outside an interactive shell.
      systemd.user.services.home-manager-auto-expire = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        Service.Environment = [
          "PATH=${nixPackage}/bin:/run/current-system/sw/bin:/usr/bin:/bin"
        ];
      };

      launchd.agents.home-manager-auto-expire = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        config = {
          EnvironmentVariables.PATH = "${nixPackage}/bin:/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          StandardOutPath = lib.mkForce "${config.home.homeDirectory}/Library/Logs/home-manager-auto-expire.log";
          StandardErrorPath = lib.mkForce "${config.home.homeDirectory}/Library/Logs/home-manager-auto-expire.log";
        };
      };
    })
  ];
}
