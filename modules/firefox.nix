{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.firefox;

  amoExtension = slug: {
    install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
    installation_mode = "force_installed";
    default_area = "menupanel";
  };

  # Initial browser.storage.local defaults for extensions that do not read
  # Firefox enterprise managed storage (policies."3rdparty".Extensions).
  extensionLocalSeeds = {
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
      inherit (cfg) package;

      # Mozilla does not publish an es-US Firefox UI language pack; install
      # es-MX (closest North American Spanish) alongside en-US so
      # RequestedLocales resolves es-US -> es-MX -> en-US cleanly.
      languagePacks = lib.mkIf (cfg.package != null) [
        "es-MX"
        "en-US"
      ];

      policies = {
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
          };
        };

        settings = {
          "browser.aboutwelcome.didSeeFinalScreen" = true;
          "browser.bookmarks.restore_default_bookmarks" = false;
          "browser.contentblocking.category" = "strict";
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
                "sidebar-button"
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
          "intl.accept_languages" = "es-US, es, en-US, en";
          "intl.locale.requested" = "es-US,es-MX,en-US";
          "signon.rememberSignons" = false;
        };
      };
    };

    # Seed extension browser.storage.local defaults via Firefox's built-in
    # JSONFile -> IndexedDB migration (ExtensionStorageIDB.sys.mjs). Keeping
    # ExtensionStorageIDB.enabled = true preserves IndexedDB storage for all
    # other extensions; on fresh profiles Firefox imports each storage.js on
    # first launch and renames it to storage.js.migrated.
    home.activation.firefoxExtensionSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] (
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
  };
}
