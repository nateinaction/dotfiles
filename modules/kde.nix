{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.kde;

  # Wrap the plain shell script so libinput-gestures always resolves gdbus from
  # the Nix store regardless of the systemd user session PATH.
  kwinOverviewGesture = pkgs.writeShellApplication {
    name = "kwin-overview-gesture";
    runtimeInputs = [ pkgs.glib ];
    text = ''
      exec ${pkgs.bash}/bin/bash ${../config/kde/kwin-overview-gesture.sh} "$@"
    '';
  };
in
{
  imports = [
    inputs.plasma-manager.homeModules.plasma-manager
  ];

  options.dotfiles.kde = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable declarative macOS-like KDE Plasma 6 desktop settings via plasma-manager.";
    };

    threeFingerOverviewGesture.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Run libinput-gestures to map 3-finger vertical touchpad swipes to KWin
        Overview (open on swipe up, close on swipe down). KWin natively handles
        3-finger left/right virtual desktop switching. Requires the user to be
        in the `input` group on the host OS (stableOS).
      '';
    };

    touchpadPointerSpeed = lib.mkOption {
      type = lib.types.nullOr (lib.types.numbers.between (-1) 1);
      default = 0.336;
      description = ''
        Pointer acceleration speed (`[-1.0, 1.0]`) applied on activation to
        every detected libinput touchpad (`ID_INPUT_TOUCHPAD=1`) in `kcminputrc`.
        KWin 6 ignores `PointerAcceleration` in `[Libinput][Defaults][Touchpad]`,
        so this populates per-device entries without hardcoding host hardware IDs.
      '';
    };

    touchpads = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      description = ''
        Optional per-device touchpad entries forwarded to
        `programs.plasma.input.touchpads`.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Install the dynamic-workspaces KWin 6 script directly into XDG_DATA_HOME
    # so KWin always discovers it without relying on XDG_DATA_DIRS propagation.
    xdg.dataFile."kwin/scripts/dynamic_workspaces".source =
      "${pkgs.kdePackages.dynamic-workspaces}/share/kwin/scripts/dynamic_workspaces";

    programs.plasma = {
      enable = true;

      # Enforce declarative KDE config cleanly on each activation (still writes
      # mutable KConfig files rather than read-only /nix/store symlinks).
      overrideConfig = true;

      workspace = {
        # macOS Finder convention: single-click selects, double-click opens.
        clickItemTo = "select";
        colorScheme = "BreezeDark";
        theme = "breeze-dark";
      };

      session.sessionRestore.restoreOpenApplicationsOnLogin = "onLastLogout";

      # Spotlight-style centered KRunner on Alt+Space and Meta+Space.
      krunner = {
        position = "center";
        shortcuts.launch = [
          "Alt+Space"
          "Meta+Space"
        ];
      };

      # stableOS excludes Konsole in favor of Alacritty (ADR 0017 / ADR 0025).
      hotkeys.commands.launch-terminal = {
        name = "Launch Alacritty";
        keys = [
          "Meta+T"
          "Ctrl+Alt+T"
        ];
        command = "alacritty";
      };

      # Converted from previous COSMIC xkb_config preferences.
      input = {
        keyboard = {
          model = "pc105";
          layouts = [
            {
              layout = "us";
              variant = "";
            }
          ];
          options = [ "caps:escape" ];
          repeatDelay = 600;
          repeatRate = 25;
        };
        inherit (cfg) touchpads;
      };

      kwin = {
        # macOS traffic-light window controls on the left.
        titlebarButtons = {
          left = [
            "close"
            "minimize"
            "maximize"
          ];
          right = [ ];
        };

        # Single horizontal strip of workspaces (macOS Spaces layout).
        # Starting with 2 desktops gives dynamic_workspaces an active workspace
        # plus an empty workspace on the right; 3-finger horizontal swipes work
        # natively in KWin when virtual desktops are arranged in a single row.
        virtualDesktops = {
          rows = 1;
          number = 2;
        };

        effects = {
          desktopSwitching = {
            animation = "slide";
            navigationWrapping = false;
          };
          minimization.animation = "magiclamp";
          blur.enable = true;
        };
      };

      panels = [
        # Top macOS-like menu bar: compact Application Menu, Global Menu,
        # system tray, and 24-hour clock (Monday week start).
        {
          location = "top";
          height = 28;
          floating = false;
          hiding = "none";
          lengthMode = "fill";
          alignment = "center";
          screen = "all";
          widgets = [
            {
              kicker = {
                icon = "start-here-kde-symbolic";
                applicationNameFormat = "nameOnly";
                behavior.sortAlphabetically = true;
              };
            }
            {
              appMenu.compactView = false;
            }
            {
              panelSpacer.expanding = true;
            }
            {
              systemTray = {
                icons = {
                  scaleToFit = true;
                  spacing = "small";
                };
              };
            }
            {
              digitalClock = {
                time.format = "24h";
                date = {
                  enable = true;
                  position = "besideTime";
                };
                calendar.firstDayOfWeek = "monday";
              };
            }
          ];
        }

        # Left floating auto-hiding application dock: Dolphin (file browser) is
        # the only pinned app; all other icons shown are running applications.
        {
          location = "left";
          height = 54;
          floating = true;
          hiding = "dodgewindows";
          lengthMode = "fit";
          alignment = "center";
          widgets = [
            {
              iconTasks = {
                launchers = [
                  "applications:org.kde.dolphin.desktop"
                ];
                appearance = {
                  showTooltips = true;
                  highlightWindows = false;
                  indicateAudioStreams = true;
                  iconSpacing = "medium";
                };
                behavior = {
                  grouping.method = "byProgramName";
                  minimizeActiveTaskOnClick = false;
                  showTasks = {
                    onlyInCurrentScreen = false;
                    onlyInCurrentDesktop = false;
                    onlyInCurrentActivity = true;
                    onlyMinimized = false;
                  };
                };
              };
            }
          ];
        }
      ];

      configFile = {
        # Default KDE apps aligned with stableOS / dotfiles (no Konsole).
        kdeglobals.General = {
          BrowserApplication = "firefox.desktop";
          TerminalApplication = "alacritty";
          TerminalService = "Alacritty.desktop";
        };

        # Generic touchpad defaults applied to every libinput touchpad without
        # hardcoding host-specific USB/I2C device IDs (converted from COSMIC).
        # libinput enum values:
        #   ClickMethod = 2 (LIBINPUT_CONFIG_CLICK_METHOD_CLICKFINGER)
        #   ScrollMethod = 1 (LIBINPUT_CONFIG_SCROLL_2FG)
        #   PointerAccelerationProfile = 2 (LIBINPUT_CONFIG_ACCEL_PROFILE_ADAPTIVE)
        #   LmrTapButtonMap = 0 (LIBINPUT_CONFIG_TAP_MAP_LRM: 1/2/3 = L/R/M)
        kcminputrc."Libinput/Defaults/Touchpad" = {
          Enabled = true;
          DisableWhileTyping = true;
          PointerAccelerationProfile = 2;
          ClickMethod = 2;
          ScrollMethod = 1;
          NaturalScroll = true;
          TapToClick = true;
          TapAndDrag = true;
          TapDragLock = false;
          LmrTapButtonMap = 0;
        };

        # Ensure Global Menu registrar daemon autoloads for the top menu bar.
        kded6rc.Module-appmenu.autoload = true;

        # Enable Overview and macOS-like dynamic horizontal workspaces, and
        # disable all hot corners / screen-edge triggers so moving the pointer
        # to the top-left Kicker menu or dock edges never fires unintended effects.
        kwinrc = {
          Plugins = {
            overviewEnabled = true;
            dynamic_workspacesEnabled = true;
          };
          Windows.ElectricBorders = 0;
          ElectricBorders = {
            TopLeft = "None";
            Top = "None";
            TopRight = "None";
            Right = "None";
            BottomRight = "None";
            Bottom = "None";
            BottomLeft = "None";
            Left = "None";
          };
          Effect-overview = {
            BorderActivate = "";
            GridBorderActivate = "";
          };
          Effect-windowview = {
            BorderActivate = "";
            BorderActivateAll = "";
            BorderActivateClass = "";
          };
        };

        # Converted from previous COSMIC system_locales (es_US -> en_US).
        plasma-localerc = {
          Formats.LANG = "es_US.UTF-8";
          Translations.LANGUAGE = "es_US:en_US";
        };

        # Skip Plasma's first-run Welcome Center and post-upgrade wizard
        # (replaces COSMIC's cosmic-initial-setup-done sentinel).
        plasma-welcomerc.General = {
          LastSeenVersion = pkgs.kdePackages.plasma-desktop.version;
          ShowUpdatePage = false;
        };
      };
    };

    # Apply PointerAcceleration per detected touchpad right after plasma-manager
    # writes kcminputrc, since KWin ignores PointerAcceleration in Defaults.
    home.activation.kdeTouchpadSpeed = lib.mkIf (cfg.touchpadPointerSpeed != null) (
      lib.hm.dag.entryAfter [ "configure-plasma" ] ''
        $DRY_RUN_CMD ${pkgs.python3}/bin/python3 ${../config/kde/apply-touchpad-speed.py} \
          --config "${config.xdg.configHome}/kcminputrc" \
          --speed "${toString cfg.touchpadPointerSpeed}" \
          --udevadm "${pkgs.systemd}/bin/udevadm"
      ''
    );

    # KWin 6.8 natively handles 3-finger swipe left/right for virtual desktop
    # switching, but hardcodes Overview to 4-finger swipe up. Use
    # libinput-gestures only for 3-finger vertical swipes so native horizontal
    # 1:1 workspace swiping remains untouched.
    xdg.configFile."libinput-gestures.conf" = lib.mkIf cfg.threeFingerOverviewGesture.enable {
      text = ''
        # 3-finger swipe up opens KWin Overview (workspaces); 3-finger swipe
        # down dismisses it. Horizontal 3-finger swipes are intentionally
        # omitted so KWin handles virtual desktop switching natively.
        gesture swipe up 3 ${kwinOverviewGesture}/bin/kwin-overview-gesture open
        gesture swipe down 3 ${kwinOverviewGesture}/bin/kwin-overview-gesture close
      '';
    };

    systemd.user.services.libinput-gestures = lib.mkIf cfg.threeFingerOverviewGesture.enable {
      Unit = {
        Description = "Touchpad 3-finger Overview gesture bridge for KDE Plasma";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        ConditionPathExists = "/dev/input";
        StartLimitBurst = 3;
        StartLimitIntervalSec = 60;
      };
      Service = {
        ExecStart = "${pkgs.libinput-gestures}/bin/libinput-gestures -c ${config.xdg.configHome}/libinput-gestures.conf";
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install = {
        WantedBy = [ "graphical-session.target" ];
      };
    };
  };
}
