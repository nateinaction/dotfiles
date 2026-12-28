{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.work;

  # azure-cli falls back to the pinned nixpkgs-azure input while upstream
  # python3Packages.fabric / invoke compatibility is tracked.
  azureCliPkg =
    if inputs ? nixpkgs-azure then
      (import inputs.nixpkgs-azure {
        inherit (pkgs.stdenv.hostPlatform) system;
      }).azure-cli
    else
      pkgs.azure-cli;

  defaultWorkPackages = [
    pkgs.acli
    pkgs.python3
    azureCliPkg
    pkgs.oci-cli
    pkgs.k3d
    pkgs.docker
    pkgs.argo-rollouts
    pkgs.php
    pkgs.phpPackages.composer
  ];
in
{
  options.dotfiles.work = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable work-machine packages, environment variables, and agent integrations.";
    };

    gcpProject = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Work GCP Vertex AI project ID (supplied by private dotfiles-work wrapper flake).";
    };

    goprivate = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Work GOPRIVATE pattern (e.g. github.com/org/*).";
    };

    atlassianSite = lib.mkOption {
      type = lib.types.str;
      default = "https://example.atlassian.net";
      description = "Work Atlassian site URL (e.g. https://org.atlassian.net).";
    };

    jiraProject = lib.mkOption {
      type = lib.types.str;
      default = "PROJ";
      description = "Default Jira project key (e.g. PROJ).";
    };

    claudeMarketplaceName = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Optional work Claude plugin marketplace name.";
    };

    claudeMarketplaceRepo = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Optional work Claude plugin marketplace GitHub repo (org/repo).";
    };

    claudePlugins = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Optional work Claude plugins (plugin@marketplace).";
    };

    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = defaultWorkPackages;
      defaultText = lib.literalExpression "default work CLI packages (acli, azure-cli, oci-cli, k3d, docker, argo-rollouts, php, composer, python3)";
      description = "Additional work-only packages installed when dotfiles.work.enable is true.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = cfg.extraPackages;

    xdg.configFile = lib.mkMerge [
      (lib.mkIf (cfg.gcpProject != "") {
        "fish/conf.d/claude-code.env.fish".text = ''
          set -gx CLAUDE_CODE_USE_VERTEX 1
          set -gx CLOUD_ML_REGION global
          set -gx ANTHROPIC_VERTEX_PROJECT_ID "${cfg.gcpProject}"
        '';
        "fish/conf.d/gemini.env.fish".text = ''
          set -gx GOOGLE_GENAI_USE_VERTEXAI true
          set -gx GOOGLE_CLOUD_PROJECT "${cfg.gcpProject}"
          set -gx GOOGLE_CLOUD_LOCATION us-central1 gemini
        '';
      })
    ];
  };
}
