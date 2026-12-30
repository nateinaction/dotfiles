{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.chromium;
  customPkgs = import ../packages { inherit pkgs; };

  # Initial writable Default/Preferences defaults seeded only on fresh profiles
  # so Chromium can mutate preferences at runtime without hitting read-only
  # /nix/store symlinks.
  initialPreferences = {
    alternate_error_pages.enabled = false;
    bookmark_bar.show_on_all_tabs = false;
    credentials_enable_service = false;
    enable_do_not_track = true;
    https_only_mode_enabled = true;
    intl.accept_languages = "es-US,es,en-US,en";
    profile = {
      # 4 = CONTENT_SETTING_SESSION_ONLY (clear cookies and site data on exit).
      default_content_setting_values.cookies = 4;
      password_manager_enabled = false;
    };
    safebrowsing.scout_reporting_enabled = false;
    url_keyed_anonymized_data_collection.enabled = false;
  };

  initialPreferencesFile = pkgs.writeText "chromium-initial-preferences.json" (
    builtins.toJSON initialPreferences
  );

  profileDir =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "$HOME/Library/Application Support/Chromium/Default"
    else
      "${config.xdg.configHome}/chromium/Default";
in
{
  options.dotfiles.chromium = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable declarative Chromium with extensions, Kagi search, and privacy defaults.";
    };

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = if pkgs.stdenv.hostPlatform.isDarwin then customPkgs.chromium-darwin else pkgs.chromium;
      defaultText = lib.literalExpression "if pkgs.stdenv.hostPlatform.isDarwin then customPkgs.chromium-darwin else pkgs.chromium";
      description = "Chromium package to manage (set to null if falling back to an externally installed Chromium).";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.chromium = {
      enable = true;
      inherit (cfg) package;

      dictionaries = [
        pkgs.hunspellDictsChromium.en_US
      ];

      # Verified Chrome Web Store IDs matching modules/firefox.nix where MV3
      # equivalents exist. ClearURLs, History Cleaner, and Enhancer for YouTube
      # are omitted because they are unavailable on the Chrome Web Store.
      extensions = [
        # uBlock Origin Lite (MV3)
        { id = "ddkjiahejlhfcafbddmgiahcphecmpfh"; }
        # 1Password
        { id = "aeblfdkhhhdcdjpifhhbdiojplfjncoa"; }
        # Kagi Search
        { id = "cdglnehniifkbagbbombnjghhcihifij"; }
        # SponsorBlock for YouTube
        { id = "mnjggcdmjocbbbhaepdhchncahnbgone"; }
        # Dark Reader
        { id = "eimadpbcbfnmbkopoojfekhnkhdbieeh"; }
        # Decentraleyes (MV3)
        { id = "ldpochfccmkkmhdbclfhpagapcfdljkj"; }
        # Privacy Badger
        { id = "pkehgijcmpdhfbdbbnkijodmdjhbjlgp"; }
        # Auto Tab Discard
        { id = "jhnleheckmknfcgijgkadoemagpecfol"; }
        # Grammarly
        { id = "kbfnbcaeplbcioakkpcpgfkobkghlhen"; }
        # Google Translate
        { id = "aapbdbdomjkkjkaonfhkkikfgjllcleb"; }
        # RenewedTab
        { id = "laljofodhebajcajogbolahbjdcnfgkf"; }
      ];
    };

    home.activation = {
      # Seed initial writable Default/Preferences on fresh profiles without
      # clobbering existing browser state.
      chromiumPreferences = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [ ! -e "${profileDir}/Preferences" ]; then
          mkdir -p "${profileDir}"
          install -m 600 ${initialPreferencesFile} "${profileDir}/Preferences"
        fi
      '';

      # On macOS, ~/Library/Preferences/org.chromium.Chromium.plist supplies
      # recommended Chromium policies without root/MDM. Only set policies with
      # can_be_recommended = true so Chromium applies them cleanly.
      chromiumMacPolicies = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          /usr/bin/defaults write org.chromium.Chromium BookmarkBarEnabled -bool false
          /usr/bin/defaults write org.chromium.Chromium PasswordManagerEnabled -bool false
          /usr/bin/defaults write org.chromium.Chromium DefaultSearchProviderEnabled -bool true
          /usr/bin/defaults write org.chromium.Chromium DefaultSearchProviderName -string "Kagi"
          /usr/bin/defaults write org.chromium.Chromium DefaultSearchProviderKeyword -string "@k"
          /usr/bin/defaults write org.chromium.Chromium DefaultSearchProviderSearchURL -string "https://kagi.com/search?q={searchTerms}"
          /usr/bin/defaults write org.chromium.Chromium HttpsOnlyMode -string "force_enabled"
          /usr/bin/defaults write org.chromium.Chromium MetricsReportingEnabled -bool false
        ''
      );
    };
  };
}
