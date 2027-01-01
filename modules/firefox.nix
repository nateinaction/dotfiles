{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.firefox;

  # nixpkgs's Darwin Firefox wrapper hardcodes
  # `exec "$out/Applications/Firefox.app/Contents/MacOS/.firefox-old"`.
  # When Home Manager copies Firefox.app into ~/Applications/Home Manager Apps,
  # executing into /nix/store auto-registers the store bundle in LaunchServices
  # alongside the copied bundle. If LaunchServices routes `open <url>` to the
  # store copy while the copied bundle is running, macOS spawns a second
  # instance that hits the profile lock and opens an empty window.
  # Rewrite the wrapper's exec target to stay inside its own bundle directory.
  patchDarwinWrapper =
    pkg:
    if pkg == null || !pkgs.stdenv.hostPlatform.isDarwin then
      pkg
    else
      let
        patched = pkg.overrideAttrs (old: {
          buildCommand = (old.buildCommand or "") + ''
            wrapper="$out/Applications/Firefox.app/Contents/MacOS/firefox"
            if [ -f "$wrapper" ]; then
              substituteInPlace "$wrapper" \
                --replace-fail \
                  "exec \"$out/Applications/Firefox.app/Contents/MacOS/.firefox-old\"" \
                  'exec "$(/usr/bin/dirname "$(/bin/realpath "$0")")/.firefox-old"'
            fi
          '';
        });
      in
      patched
      // lib.optionalAttrs (pkg ? override) {
        override = lib.setFunctionArgs (args: patchDarwinWrapper (pkg.override args)) (
          lib.functionArgs pkg.override
        );
      };

  amoExtension = slug: {
    install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
    installation_mode = "force_installed";
    default_area = "menupanel";
  };

  # Initial browser.storage.local defaults for extensions that do not read
  # Firefox enterprise managed storage (policies."3rdparty".Extensions).
  extensionLocalSeeds = {
    # Dark Reader (disabled by default; enable per site as needed).
    # Dark Reader reads browser.storage.sync by default and runs a v0 -> v2
    # migration that resets enabledByDefault unless schemeVersion = 2 and
    # syncSettings = false are seeded in browser.storage.local.
    "addon@darkreader.org" = {
      enabledByDefault = false;
      schemeVersion = 2;
      syncSettings = false;
    };

    # Enhancer for YouTube
    "enhancerforyoutube@maximerf.addons.mozilla.org" = {
      controls = [
        "speed-minus"
        "speed-plus"
      ];
      controlspeed = false;
      hidecardsendscreens = true;
      hidechat = true;
      hidecomments = true;
      hiderelated = true;
      hideshorts = true;
      localecode = "en_US";
      localedir = "ltr";
      overridespeeds = true;
      speed = 1;
      speedvariation = 0.5;
      theatermode = true;
    };

    # History Cleaner (auto-delete history older than 30 days)
    "{a138007c-5ff6-4d10-83d9-0afaf0efbe5e}" = {
      behavior = "days";
      days = 30;
      deleteMode = "timer";
      downloads = false;
      icon = "theme";
      idleLength = 60;
      notifications = false;
      timerInterval = 1440;
    };

    # Renewed Tab (locked Clock + spacer + Quotes layout, onboarding & telemetry off)
    "{166411f2-402a-4bca-a3da-38b795ec8007}" = {
      fetchWebsiteIconsLocally = false;
      locked = true;
      onboarding_completed = true;
      onboarding_opened_reported = true;
      posthog_consent = {
        optedIn = false;
        consentVersion = 1;
        answeredAt = {
          __type__ = "date";
          value = "2026-12-29T23:55:30.727Z";
        };
        appVersion = "v1.27.2";
        source = "onboarding";
      };
      "widget-state-1" = {
        showSeconds = false;
        dateStyle = 0;
      };
      "widget-state-3" = { };
      "widget-state-6" = {
        categories = {
          motivation = true;
          wisdom = true;
          life = true;
          love = true;
        };
      };
      widgets = [
        {
          type = "Clock";
          theme = {
            showPanelBG = false;
            listBoxStyle = 0;
            textColor = "#ffffff";
            showText = true;
            fontScaling = 100;
          };
          id = 1;
          position = {
            __type__ = "vec2";
            x = 0;
            y = 0;
          };
          size = {
            __type__ = "vec2";
            x = 15;
            y = 2;
          };
        }
        {
          type = "Invisible";
          theme = {
            showPanelBG = false;
            listBoxStyle = 0;
            showText = true;
            fontScaling = 100;
          };
          id = 3;
          position = {
            __type__ = "vec2";
            x = 0;
            y = 2;
          };
          size = {
            __type__ = "vec2";
            x = 15;
            y = 1;
          };
        }
        {
          type = "Quotes";
          theme = {
            showPanelBG = false;
            listBoxStyle = 0;
            textColor = "#ffffff";
            showText = true;
            fontScaling = 100;
          };
          id = 6;
          position = {
            __type__ = "vec2";
            x = 0;
            y = 3;
          };
          size = {
            __type__ = "vec2";
            x = 15;
            y = 2;
          };
        }
      ];
    };
  };
in
{
  options.dotfiles.firefox = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable declarative native Firefox with extensions, Kagi search, and preferences.";
    };

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = pkgs.firefox;
      defaultText = lib.literalExpression "pkgs.firefox";
      description = "Firefox package to manage (set to null on macOS if falling back to an externally installed Firefox.app).";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.firefox = {
      enable = true;
      package = patchDarwinWrapper cfg.package;

      # Mozilla does not publish an es-US Firefox UI language pack; install
      # es-MX (closest North American Spanish) alongside en-US so
      # RequestedLocales resolves es-US -> es-MX -> en-US cleanly.
      languagePacks = lib.mkIf (cfg.package != null) [
        "es-MX"
        "en-US"
      ];

      policies = {
        AutofillCreditCardEnabled = false;
        DisableTelemetry = true;
        DisableFirefoxStudies = true;
        DisablePocket = true;
        DisplayBookmarksToolbar = "never";
        OfferToSaveLogins = false;
        PasswordManagerEnabled = false;
        RequestedLocales = [
          "es-US"
          "es-MX"
          "en-US"
        ];
        ExtensionSettings = {
          "uBlock0@raymondhill.net" = amoExtension "ublock-origin";
          "{d634138d-c276-4fc8-924b-40a0ea21d284}" = amoExtension "1password-x-password-manager" // {
            default_area = "navbar";
          };
          "search@kagi.com" = amoExtension "kagi-search-for-firefox";
          "sponsorBlocker@ajay.app" = amoExtension "sponsorblock";
          "addon@darkreader.org" = amoExtension "darkreader" // {
            default_area = "navbar";
          };
          "{74145f27-f039-47ce-a470-a662b129930a}" = amoExtension "clearurls";
          "jid1-BoFifL9Vbdl2zQ@jetpack" = amoExtension "decentraleyes";
          "jid1-MnnxcxisBPnSXQ@jetpack" = amoExtension "privacy-badger17";
          "{c2c003ee-bd69-42a2-b0e9-6f34222cb046}" = amoExtension "auto-tab-discard";
          "{a138007c-5ff6-4d10-83d9-0afaf0efbe5e}" = amoExtension "history-cleaner";
          "87677a2c52b84ad3a151a4a72f5bd3c4@jetpack" = amoExtension "grammarly-1";
          "enhancerforyoutube@maximerf.addons.mozilla.org" = amoExtension "enhancer-for-youtube";
          "jid1-93WyvpgvxzGATw@jetpack" = amoExtension "to-google-translate";
          "{166411f2-402a-4bca-a3da-38b795ec8007}" = amoExtension "renewed-tab";
        };
      };

      profiles.default = {
        id = 0;
        isDefault = true;

        search = {
          force = true;
          default = "Kagi";
          privateDefault = "Kagi";
          engines = {
            Kagi = {
              urls = [
                {
                  template = "https://kagi.com/search";
                  params = [
                    {
                      name = "q";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];
              definedAliases = [ "@k" ];
            };
            bing.metaData.hidden = true;
            ddg.metaData.hidden = true;
            ebay.metaData.hidden = true;
            google.metaData.hidden = true;
            mercadolibre-mx.metaData.hidden = true;
            perplexity.metaData.hidden = true;
            wikipedia.metaData.hidden = true;
            wikipedia-es.metaData.hidden = true;
          };
        };

        settings = {
          "browser.aboutwelcome.didSeeFinalScreen" = true;
          "browser.bookmarks.restore_default_bookmarks" = false;
          "browser.contentblocking.category" = "strict";
          "browser.toolbarbuttons.introduced.sidebar-button" = true;
          "browser.toolbars.bookmarks.visibility" = "never";
          "browser.uiCustomization.state" = builtins.toJSON {
            placements = {
              widget-overflow-fixed-list = [ ];
              unified-extensions-area = [
                "search_kagi_com-browser-action"
                "enhancerforyoutube_maximerf_addons_mozilla_org-browser-action"
                "_74145f27-f039-47ce-a470-a662b129930a_-browser-action"
                "_c2c003ee-bd69-42a2-b0e9-6f34222cb046_-browser-action"
                "_a138007c-5ff6-4d10-83d9-0afaf0efbe5e_-browser-action"
                "jid1-bofifl9vbdl2zq_jetpack-browser-action"
                "87677a2c52b84ad3a151a4a72f5bd3c4_jetpack-browser-action"
                "jid1-mnnxcxisbpnsxq_jetpack-browser-action"
                "ublock0_raymondhill_net-browser-action"
                "sponsorblocker_ajay_app-browser-action"
              ];
              nav-bar = [
                "back-button"
                "forward-button"
                "stop-reload-button"
                "customizableui-special-spring1"
                "vertical-spacer"
                "urlbar-container"
                "customizableui-special-spring2"
                "downloads-button"
                "reset-pbm-toolbar-button"
                "unified-extensions-button"
                "_d634138d-c276-4fc8-924b-40a0ea21d284_-browser-action"
                "addon_darkreader_org-browser-action"
              ];
              toolbar-menubar = [ "menubar-items" ];
              TabsToolbar = [
                "tabbrowser-tabs"
                "new-tab-button"
                "customizableui-special-spring3"
                "alltabs-button"
                "smartwindow-group-tabs-button"
                "ai-window-toggle"
              ];
              vertical-tabs = [ ];
              PersonalToolbar = [
                "import-button"
                "personal-bookmarks"
              ];
            };
            seen = [
              "reset-pbm-toolbar-button"
              "ai-window-toggle"
              "smartwindow-group-tabs-button"
              "developer-button"
              "search_kagi_com-browser-action"
              "jid1-mnnxcxisbpnsxq_jetpack-browser-action"
              "ublock0_raymondhill_net-browser-action"
              "sponsorblocker_ajay_app-browser-action"
              "enhancerforyoutube_maximerf_addons_mozilla_org-browser-action"
              "_74145f27-f039-47ce-a470-a662b129930a_-browser-action"
              "addon_darkreader_org-browser-action"
              "_c2c003ee-bd69-42a2-b0e9-6f34222cb046_-browser-action"
              "_a138007c-5ff6-4d10-83d9-0afaf0efbe5e_-browser-action"
              "jid1-bofifl9vbdl2zq_jetpack-browser-action"
              "87677a2c52b84ad3a151a4a72f5bd3c4_jetpack-browser-action"
              "_d634138d-c276-4fc8-924b-40a0ea21d284_-browser-action"
              "screenshot-button"
            ];
            dirtyAreaCache = [
              "nav-bar"
              "TabsToolbar"
              "vertical-tabs"
              "unified-extensions-area"
              "toolbar-menubar"
              "PersonalToolbar"
            ];
            currentVersion = 28;
            newElementCount = 3;
          };
          "dom.security.https_only_mode" = true;
          "extensions.formautofill.creditCards.enabled" = false;
          "intl.accept_languages" = "es-US, es, en-US, en";
          "intl.locale.requested" = "es-US,es-MX,en-US";
          "privacy.clearOnShutdown_v2.browsingHistoryAndDownloads" = false;
          "privacy.clearOnShutdown_v2.cache" = true;
          "privacy.clearOnShutdown_v2.cookiesAndStorage" = true;
          "privacy.clearOnShutdown_v2.formdata" = true;
          "privacy.globalprivacycontrol.enabled" = true;
          "privacy.sanitize.sanitizeOnShutdown" = true;
          "sidebar.visibility" = "hide-on-close";
          "signon.rememberSignons" = false;
        };
      };
    };

    # Seed extension browser.storage.local defaults via Firefox's built-in
    # JSONFile -> IndexedDB migration (ExtensionStorageIDB.sys.mjs). Keeping
    # ExtensionStorageIDB.enabled = true preserves IndexedDB storage for all
    # other extensions; on fresh profiles Firefox imports each storage.js on
    # first launch and renames it to storage.js.migrated.
    home.activation = {
      firefoxExtensionSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] (
        let
          profileDir = "$HOME/${config.programs.firefox.profilesPath}/default";
          seedOne =
            extId: settings:
            let
              safeName = builtins.replaceStrings [ "{" "}" "@" ] [ "" "" "_" ] extId;
              seedFile = pkgs.writeText "firefox-ext-${safeName}-storage.json" (builtins.toJSON settings);
            in
            ''
              ext_dir="${profileDir}/browser-extension-data/${extId}"
              migrated_pref='extensions.webextensions.ExtensionStorageIDB.migrated.${extId}'
              if [ ! -e "$ext_dir/storage.js" ] \
                && [ ! -e "$ext_dir/storage.js.migrated" ] \
                && ! grep -Fq "$migrated_pref" "${profileDir}/prefs.js" 2>/dev/null; then
                mkdir -p "$ext_dir"
                install -m 644 ${seedFile} "$ext_dir/storage.js"
              fi
            '';
        in
        lib.concatStringsSep "\n" (lib.mapAttrsToList seedOne extensionLocalSeeds)
      );

      # Ensure LaunchServices prefers the copied Home Manager Firefox.app over
      # any /nix/store Firefox.app bundles left over from previous launches.
      firefoxLaunchServices =
        lib.mkIf
          (pkgs.stdenv.hostPlatform.isDarwin && cfg.package != null && config.targets.darwin.copyApps.enable)
          (
            lib.hm.dag.entryAfter [ "copyApps" ] ''
              lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
              app_bundle="$HOME/${config.targets.darwin.copyApps.directory}/Firefox.app"
              if [ -x "$lsregister" ] && [ -d "$app_bundle" ]; then
                while IFS= read -r store_app; do
                  [ -n "$store_app" ] && run "$lsregister" -u "$store_app" >/dev/null 2>&1 || true
                done < <(
                  "$lsregister" -dump 2>/dev/null \
                    | /usr/bin/sed -n 's/^path:[[:space:]]*\(\/nix\/store\/[^[:space:]]*firefox[^[:space:]]*\/Applications\/Firefox\.app\).*/\1/p' \
                    | /usr/bin/sort -u
                )
                run "$lsregister" -f "$app_bundle" >/dev/null 2>&1 || true
              fi
            ''
          );
    };
  };
}
