{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  workCfg = config.dotfiles.work;
  customPkgs = import ../packages { inherit pkgs; };

  staticSkillNames = [
    "code-style"
    "containers"
    "gcp-infra"
    "go"
    "infrastructure"
    "nix-flake"
    "renovate"
    "repo-setup"
    "rust-setup"
    "typescript-setup"
  ];

  # Expose mattpocock/skills entries declared in its plugin manifest directly
  # from the pinned flake input (replaces .chezmoiexternal.toml + shell script).
  mattpocockManifest = builtins.fromJSON (
    builtins.readFile "${inputs.mattpocock-skills}/.claude-plugin/plugin.json"
  );
  mattpocockSkillLinks = builtins.listToAttrs (
    map (
      rel:
      let
        cleanRel = lib.removePrefix "./" rel;
        name = builtins.baseNameOf cleanRel;
      in
      {
        name = ".agents/skills/${name}";
        value.source = "${inputs.mattpocock-skills}/${cleanRel}";
      }
    ) mattpocockManifest.skills
  );

  staticSkillFiles = builtins.listToAttrs (
    lib.concatMap (name: [
      {
        name = ".agents/skills/${name}";
        value.source = ../config/agents/skills/${name};
      }
      {
        name = ".claude/skills/${name}";
        value.source = ../config/agents/skills/${name};
      }
    ]) staticSkillNames
  );

  claudeSettings = {
    "$schema" = "https://json.schemastore.org/claude-code-settings.json";
    env = {
      CLAUDE_CODE_SUPPRESS_SESSION_ATTRIBUTION = "1";
      CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";
      CLAUDE_CODE_ENABLE_AUTO_MODE = "1";
      DISABLE_ERROR_REPORTING = "1";
    };
    attribution = {
      commit = "";
      pr = "";
      sessionUrl = false;
    };
    model = "sonnet";
    hooks = {
      SessionStart = [
        {
          matcher = "^(startup|resume|clear|compact|fork)$";
          hooks = [
            {
              type = "command";
              command = "bash '${config.home.homeDirectory}/.claude/hooks/herdr-agent-state.sh' session";
              timeout = 10;
            }
          ];
        }
      ];
    };
    statusLine = {
      type = "command";
      command = "~/.claude/statusline.sh";
    };
    enabledPlugins = {
      "gopls-lsp@claude-plugins-official" = true;
      "mattpocock-skills@mattpocock" = true;
    }
    // lib.optionalAttrs workCfg.enable (
      builtins.listToAttrs (
        map (plugin: {
          name = plugin;
          value = true;
        }) workCfg.claudePlugins
      )
    );
    extraKnownMarketplaces = {
      mattpocock = {
        source = {
          source = "github";
          repo = "mattpocock/skills";
        };
      };
    }
    //
      lib.optionalAttrs
        (workCfg.enable && workCfg.claudeMarketplaceName != "" && workCfg.claudeMarketplaceRepo != "")
        {
          ${workCfg.claudeMarketplaceName} = {
            source = {
              source = "github";
              repo = workCfg.claudeMarketplaceRepo;
            };
          };
        };
    effortLevel = "medium";
    tui = "fullscreen";
  };

  claudeSettingsFile = pkgs.writeText "claude-settings.json" (builtins.toJSON claudeSettings);

  nixOptimiseScript = pkgs.writeShellScript "nix-store-optimise" ''
    exec ${pkgs.nix}/bin/nix store optimise
  '';

  opencodeConfig = {
    "$schema" = "https://opencode.ai/config.json";
    instructions = [ "${config.home.homeDirectory}/.claude/CLAUDE.md" ];
    plugins = [
      {
        package = "github:nateinaction/opencode-plugin-auto-classifier#199f21669aa3f62ad73f88a700d03b5cc0672b3c";
        options =
          if workCfg.enable then
            {
              provider = "openrouter";
              endpoint = "http://localhost:11434/v1/systemone";
              model = "pplx-decider-flash";
              apiKey = "ollama";
              timeoutMs = 30000;
              mode = "auto-mode";
              failMode = "closed";
              debug = false;
              onUncertain = "tiered";
              fallbackModel = "ollama/inkling-2-mini:latest";
            }
          else
            {
              provider = "openrouter";
              mode = "auto-mode";
              failMode = "closed";
              debug = false;
              onUncertain = "tiered";
              fallbackModel = "openrouter/~deepseek/deepseek-flash-latest";
            };
      }
    ];
    providers.openrouter.headers."X-OpenRouter-Cache" = "true";
  };

  inherit (workCfg) atlassianSite;
  jiraProj = workCfg.jiraProject;

  atlassianSkillMd = ''
    ---
    name: atlassian
    description: Jira and Confluence through the `acli` CLI. Use for any read or write of tickets, comments, links, or pages, and when another skill says "publish to the issue tracker", "fetch the relevant ticket", or "wayfinding operations".
    ---

    # Atlassian (Jira and Confluence)

    Issues and specs live in Jira, default project key **${jiraProj}**. A repo's own
    `docs/agents/issue-tracker.md` overrides this skill.

    `acli`'s flags vary by version (check `--help`), and its help text and success
    messages can be wrong: verify any write you can't cheaply undo.

    ## Jira

    - **Read** ("fetch the relevant ticket"):
      `acli jira workitem view ${jiraProj}-<number>`.
    - **List**: `acli jira workitem search --jql "project = ${jiraProj} AND ..."`.
    - **Create** ("publish to the issue tracker"):
      `acli jira workitem create --from-json workitem.json --json`
      (`--generate-json` prints a template). Projects often require custom fields
      that only the JSON form can set; take field IDs and shapes from the repo's
      issue-tracker doc or an existing issue
      (`acli jira workitem view ${jiraProj}-<number> --fields '*all' --json`). Set an
      Epic parent with `"parent": {"key": "${jiraProj}-<number>"}` under
      `additionalAttributes`. The description must be ADF (below); set it with
      `jaq --slurpfile d desc.json '.description = $d[0]' workitem.json`.
    - **Comment**: read [comments.md](comments.md) before drafting one.
    - **Labels**: `acli jira workitem edit --key ${jiraProj}-<number> --labels "..."` /
      `--remove-labels "..."`. Triage labels, verbatim: `needs-triage`, `needs-info`,
      `ready-for-agent`, `ready-for-human`, `wontfix`. PRs are not a triage surface.
    - **Transition**: `acli jira workitem transition --key ${jiraProj}-<number> --status "Closed"`.
      Verify the project's terminal status; some workflows have no "Done".
    - **Assign / claim**: `acli jira workitem assign --key <key> --assignee "@me"`.
    - **Links, blocking, wayfinding maps**: read [links.md](links.md) first. `acli`
      silently reverses or omits link data.

    ## Markdown to ADF

    Jira posts plain text as one unformatted paragraph. Write descriptions and
    comments in Markdown and convert:

    ```sh
    md2adf=~/.agents/skills/atlassian/scripts/md2adf.py
    $md2adf --site ${atlassianSite} --project ${jiraProj} < in.md > out.json
    ```

    Write ticket keys bare (`${jiraProj}-1234`) to get smart links; repeat
    `--project` for each project referenced. Mermaid, images, and HTML are
    unsupported (the script's docstring lists what is); draw diagrams in fenced code
    blocks.

    ## Confluence

    `acli confluence` has `page`, `space`, and `blog`. Pages can be read but not
    created or edited.

    - **Read a page**: `acli confluence page view --id <id> --body-format storage`
      (or `atlas_doc_format`, `view`); add `--json`, `--include-labels`,
      `--include-direct-children`, `--include-version` as needed.
    - **Spaces**: `acli confluence space list` / `view`.
  '';

  atlassianCommentsMd = ''
    # Writing Jira comments

    A comment is read by a teammate skimming the ticket weeks later. Write it so
    the first two lines carry the news and the rest is scannable: headings, short
    paragraphs, tables, lists, code formatting.

    ## Posting

    Convert to ADF as in [SKILL.md](SKILL.md), then:

    ```sh
    acli jira workitem comment create --key ${jiraProj}-<number> --body-file out.json
    ```

    To edit in place, use
    `acli jira workitem comment update --key ${jiraProj}-<number> --id <id> --body-adf out.json`
    (`--notify` to notify watchers); `comment list --json` gives the id.

    ## Shape

    Every comment opens with a **title line** and a **bottom line**:

    ```markdown
    ### <Kind>: <subject>

    <One or two sentences: the result, decision, or state, and what it means for the ticket.>
    ```

    Put the bottom line in a callout panel (`> [!INFO]`, `[!SUCCESS]`,
    `[!WARNING]`, `[!ERROR]`) when it is a result or a blocker the reader must
    see. Use at most one panel per comment.

    Then add sections that fit the kind of comment. These are starting points; pick
    the smallest set that makes the point, rename or merge sections as needed, and
    drop any that would be empty.

    | Kind | Sections |
    | --- | --- |
    | Status update | Bottom line · Changes (table: Repo, PR, State, Notes) · Merge order (numbered) · Next |
    | Investigation | Bottom line · Setup · Method · Results (table) · Conclusion · Open questions · Next |
    | Test or benchmark | Bottom line · Command (code block) · Results (table with a Change column) · Takeaways · Caveats |
    | Decision or resolution | Decision · Accepted trade-offs · Consequences · Next |
  '';

  atlassianLinksMd = ''
    # Jira links and wayfinding

    - **Map**: an Epic labelled `wayfinder:map`; tickets are its children
      (`parent = ${jiraProj}-<map>`).
    - **Claim**: assign the ticket to `@me`.
    - **Block**: `acli jira workitem link create --out <blocked> --in <blocker> --type Blocks --yes`.
      The flag names and success message are the inverse of the result: wire one
      link, confirm it with
      `acli jira workitem view <blocked> --fields '*all' --json | jaq .fields.issuelinks`
      (blocked side shows "is blocked by"), then wire the rest. To reverse a link,
      `link delete --id` it first; creating over an existing pair is a silent no-op.
    - **Read links**: only `view --fields '*all' --json` carries both directions.
      `search --fields` rejects `issuelinks`, `link list` omits inward keys,
      `search --fields key --json` returns nulls, and `view --fields` with a comma
      list including `issuelinks` errors. To read a map's children, get the keys
      with `search --fields summary`, then `view --fields '*all' --json` each.
  '';

  atlassianSkillPkg = pkgs.runCommand "atlassian-skill" { } ''
    mkdir -p $out/scripts
    cat > $out/SKILL.md <<'EOF'
    ${atlassianSkillMd}
    EOF
    cat > $out/comments.md <<'EOF'
    ${atlassianCommentsMd}
    EOF
    cat > $out/links.md <<'EOF'
    ${atlassianLinksMd}
    EOF
    install -Dm755 ${../config/agents/skills/atlassian/scripts/md2adf.py} $out/scripts/md2adf.py
  '';

  claudeMd = ''
    # Agent Directives

    ## Working in a repo

    ### Git

    - Never attribute Claude or Claude Code anywhere — commit messages, GitHub
      issues/PRs, or documentation.
    - Never co-author commits or PRs.
    - Commit subjects and PR titles are conventional commits (`feat: add dry run`)
      unless the repo does otherwise.
    - Repos clone to `~/code/<provider>/<path>`, mirroring the URL (e.g. `~/code/github.com/rupa/z/` ← `https://github.com/rupa/z/`).

    ### Scratch files

    - Write throwaway files to the scratch directory (`$TMPDIR`), not the repo.

    ### Dependencies: use Nix

    Manage project and development dependencies with **Nix**, not system packages or
    ad-hoc global installs. Add them to the repo's `flake.nix`, not globally. A shared
    repo that already manages its tooling another way keeps it.

    Agent shells don't load direnv: run a repo's tools with `nix develop -c <cmd>`,
    `git commit` included so hooks find their tools.

    Load the **`nix-flake`** skill before creating or editing a flake.
    ${lib.optionalString workCfg.enable ''

      ### Pull requests

      Put the Jira ticket at the end of every PR title, e.g.
      `feat: add zone migration dry-run [${jiraProj}-123]`. If you don't know the ticket,
      ask rather than guess.
    ''}
    ## Code

    Before writing or reviewing code in any language, load the **`code-style`**
    skill. The rules below are the ones that hold whether or not you loaded it.

    **Non-negotiable:**

    - Fail closed. A failed authorization check, signature verification, or parse
      denies the operation; the failure branch is never the permissive one.
    - Never assemble a query, command line, path, or template by concatenating
      untrusted input. Parameterized queries, argument arrays, traversal-rejecting
      path joins, escaping by the library that owns the format.
    - Secrets are read at the edge and passed inward as values. Never committed,
      never a default in code, never in a fixture or comment. A secret reaching a
      log, an error message, or a stack trace is a bug.
  '';

  secretsEnvFish = ''
    # On-demand 1Password secret injection.
    #
    # Secrets are fetched per command via `op read` rather than written as plaintext
    # files under ~/.config/fish/conf.d/ or exported globally into every shell and
    # agent subprocess.
    #
    # Usage:
    #   with-secret <name> <command...>
    #   Names: openai, openrouter, xeno-canto${lib.optionalString workCfg.enable ", anthropic, github, pagerduty, sonarqube"}
    function with-secret
        if test (count $argv) -lt 2
            echo "Usage: with-secret <name> <command...>" >&2
            return 2
        end

        set -l name $argv[1]
        set -l cmd $argv[2..]

        switch $name
            case openai
                set -l val (op read "op://Private/qejvepduvmtb4dkczaeqfmcobq/add more/API Key")
                or return $status
                env OPENAI_API_KEY=$val $cmd
            case openrouter
                set -l val (op read "op://Private/OpenRouter/api keys/Coding")
                or return $status
                env OPENROUTER_API_KEY=$val $cmd
            case xeno-canto
                set -l val (op read "op://Private/o7zhxv6r4zrwvjktnv32etz4wy/add more/API Key")
                or return $status
                env XC_KEY=$val $cmd
    ${lib.optionalString workCfg.enable ''
      case anthropic
          set -l val (op read "op://Private/qj4lar55hwb2k5gawik3yk2tsq/add more/API Key")
          or return $status
          env ANTHROPIC_API_KEY=$val $cmd
      case github
          set -l val (op read "op://Private/2g6ldw7nu5hevfydblhk5oevv4/Tokens/Work")
          or return $status
          env GITHUB_TOKEN=$val $cmd
      case pagerduty
          set -l val (op read "op://Private/Pagerduty/API Key 1")
          or return $status
          env PAGERDUTY_API_KEY=$val $cmd
      case sonarqube
          set -l token (op read "op://Private/l6o5ba3l4jqpohe7tqfst3gtmu/password")
          or return $status
          set -l url (op read "op://Private/l6o5ba3l4jqpohe7tqfst3gtmu/website")
          or return $status
          env SONARQUBE_TOKEN=$token SONARQUBE_URL=$url $cmd
    ''}
            case '*'
                echo "with-secret: unknown secret '$name'" >&2
                return 2
        end
    end
    ${lib.optionalString workCfg.enable ''

      # Inject HOMEBREW_GITHUB_API_TOKEN only when running brew.
      function brew
          if not set -q HOMEBREW_GITHUB_API_TOKEN
              set -l token (op read "op://Private/2g6ldw7nu5hevfydblhk5oevv4/Tokens/Work Homebrew")
              or return $status
              env HOMEBREW_GITHUB_API_TOKEN=$token command brew $argv
          else
              command brew $argv
          end
      end
    ''}
  '';
in
{
  imports = [
    ./updates.nix
    ./work.nix
  ];

  options.dotfiles = {
    gui.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install desktop GUI user applications (Alacritty, Obsidian, Anki, Antigravity Hub).";
    };
  };

  config = {
    programs.home-manager.enable = true;

    # Keep font registration declarative across Linux and macOS (ADR 0023).
    fonts.fontconfig.enable = true;

    home = {
      stateVersion = lib.mkDefault "26.11";

      packages = [
        pkgs.age
        pkgs.android-tools
        pkgs.antigravity-cli
        pkgs.claude-code
        pkgs.direnv
        pkgs.fish
        pkgs.fzf
        pkgs.gh
        pkgs.git
        customPkgs.grok-build
        (pkgs.google-cloud-sdk.withExtraComponents [
          pkgs.google-cloud-sdk.components.gke-gcloud-auth-plugin
        ])
        pkgs.gnupg
        pkgs.helix
        pkgs.herdr
        pkgs.hey
        pkgs.jaq
        pkgs.nerd-fonts.jetbrains-mono
        pkgs.nix-direnv
        customPkgs.opencode-v2
        pkgs.starship
        pkgs.tailscale
        pkgs.watch
        pkgs.yq-go
        pkgs.zellij
        pkgs.zoxide

        # Go toolchain
        pkgs.go_1_27
        pkgs.gopls
        pkgs.golangci-lint
        pkgs.golangci-lint-langserver
        pkgs.delve

        # Python tooling
        pkgs.uv

        # Rust toolchain
        pkgs.cargo
        pkgs.rustc

        # Container image tooling
        pkgs.crane
        pkgs.container-structure-test
        pkgs.dive

        # Kubernetes tooling
        pkgs.kubectl
        pkgs.kubectx
        pkgs.kustomize
        pkgs.k9s

        # Terraform tooling
        pkgs.tenv
      ]
      ++ lib.optionals config.dotfiles.gui.enable [
        pkgs.alacritty
        pkgs.anki-bin
        pkgs.antigravity-hub
        pkgs.obsidian
      ];

      file =
        staticSkillFiles
        // mattpocockSkillLinks
        // {
          ".agents/skills/atlassian".source = atlassianSkillPkg;
          ".claude/skills/atlassian".source = atlassianSkillPkg;
          ".bashrc".source = ../config/bash/bashrc;
          ".gitconfig".source = ../config/git/gitconfig;
          ".gitignore".source = ../config/git/gitignore;
          ".claude/CLAUDE.md".text = claudeMd;
          ".claude/statusline.sh" = {
            source = ../config/claude/statusline.sh;
            executable = true;
          };
          ".claude/hooks/herdr-agent-state.sh" = {
            source = ../config/claude/hooks/herdr-agent-state.sh;
            executable = true;
          };
          ".gnupg/gpg-agent.conf".text = ''
            pinentry-program ${
              if pkgs.stdenv.hostPlatform.isDarwin then
                "${pkgs.pinentry_mac}/bin/pinentry-mac"
              else
                "${pkgs.pinentry-curses}/bin/pinentry-curses"
            }
          '';
        };

      # Deploy ~/.claude/settings.json as a writable copy so Claude Code can
      # mutate settings at runtime without failing on read-only /nix/store links.
      activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        mkdir -p "$HOME/.claude"
        install -m 600 ${claudeSettingsFile} "$HOME/.claude/settings.json"
      '';
    };

    xdg.configFile = {
      "direnv/direnvrc".source = ../config/direnv/direnvrc;
      "direnv/direnv.toml".source = ../config/direnv/direnv.toml;
      "helix/config.toml".source = ../config/helix/config.toml;
      "helix/themes".source = ../config/helix/themes;
      "nix/nix.conf".source = ../config/nix/nix.conf;
      "starship.toml".source = ../config/starship.toml;
      "zellij/config.kdl".source = ../config/zellij/config.kdl;
      "zellij/layouts".source = ../config/zellij/layouts;

      "fish/config.fish".source = ../config/fish/config.fish;
      "fish/conf.d/gpg.env.fish".source = ../config/fish/conf.d/gpg.env.fish;
      "fish/conf.d/jq.env.fish".source = ../config/fish/conf.d/jq.env.fish;
      "fish/conf.d/kubernetes.env.fish".source = ../config/fish/conf.d/kubernetes.env.fish;
      "fish/conf.d/node.env.fish".source = ../config/fish/conf.d/node.env.fish;
      "fish/conf.d/ollama.env.fish".source = ../config/fish/conf.d/ollama.env.fish;
      "fish/conf.d/op.env.fish".source = ../config/fish/conf.d/op.env.fish;
      "fish/conf.d/opencode.env.fish".source = ../config/fish/conf.d/opencode.env.fish;
      "fish/conf.d/post-nix-direnv.env.fish".source = ../config/fish/conf.d/post-nix-direnv.env.fish;
      "fish/conf.d/python.env.fish".source = ../config/fish/conf.d/python.env.fish;
      "fish/conf.d/rust.env.fish".source = ../config/fish/conf.d/rust.env.fish;
      "fish/conf.d/starship.env.fish".source = ../config/fish/conf.d/starship.env.fish;
      "fish/conf.d/tenv.completion.fish".source = ../config/fish/conf.d/tenv.completion.fish;
      "fish/conf.d/weather.env.fish".source = ../config/fish/conf.d/weather.env.fish;
      "fish/conf.d/zellij.env.fish".source = ../config/fish/conf.d/zellij.env.fish;
      "fish/conf.d/zoxide.env.fish".source = ../config/fish/conf.d/zoxide.env.fish;

      "fish/conf.d/golang.env.fish".text = ''
        #!/usr/bin/env fish
        # Golang configuration

        set -gx GOPATH "$HOME/go"
        set -gx PATH $PATH "$GOPATH/bin"
        ${lib.optionalString (workCfg.enable && workCfg.goprivate != "") ''
          set -gx GOPRIVATE "${workCfg.goprivate}"
        ''}
      '';

      "fish/conf.d/secrets.env.fish".text = secretsEnvFish;

      "opencode/opencode.jsonc".text = builtins.toJSON opencodeConfig;
    }
    // lib.optionalAttrs config.dotfiles.gui.enable {
      "alacritty/alacritty.toml".text = ''
        [font]
        size = 12.0

        [[keyboard.bindings]]
        key = "Return"
        mods = "Shift"
        chars = "\u001B\r"

        [terminal]

        [terminal.shell]
        program = "${pkgs.fish}/bin/fish"
        args = ["-i", "-c", "set -gx SHELL (status fish-path); exec herdr"]
      '';
    };

    # Keep ~/.ssh/config declarative while leaving private keys and machine-local
    # host blocks (~/.ssh/config.local) outside Nix.
    programs.ssh = {
      enable = lib.mkDefault true;
      enableDefaultConfig = false;
      includes = [ "~/.ssh/config.local" ];
      settings."*" = {
        AddKeysToAgent = "yes";
        ServerAliveInterval = 60;
        ServerAliveCountMax = 3;
      };
    };

    # Expire old Home Manager generations and garbage-collect unreachable Nix
    # store paths weekly (launchd agent on macOS, systemd user timer on Linux).
    services.home-manager.autoExpire = {
      enable = true;
      frequency = "weekly";
      timestamp = "-14 days";
      store = {
        cleanup = true;
        options = "--delete-older-than 14d";
      };
    };

    # Hard-link duplicate files in /nix/store weekly (Sundays 03:00, after
    # autoExpire GC runs at Sunday 00:00). Avoids auto-optimise-store on macOS
    # APFS during concurrent builds.
    launchd.agents.nix-optimise = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      enable = true;
      config = {
        ProgramArguments = [ (toString nixOptimiseScript) ];
        ProcessType = "Background";
        StartCalendarInterval = {
          Weekday = 0;
          Hour = 3;
          Minute = 0;
        };
        StandardOutPath = "${config.home.homeDirectory}/Library/Logs/nix-optimise.log";
        StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/nix-optimise.log";
      };
    };

    systemd.user = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      services.nix-optimise = {
        Unit.Description = "Optimise the Nix store (hard-link identical files)";
        Service = {
          Type = "oneshot";
          ExecStart = toString nixOptimiseScript;
        };
      };
      timers.nix-optimise = {
        Unit.Description = "Weekly Nix store optimisation";
        Timer = {
          OnCalendar = "Sun *-*-* 03:00:00";
          Persistent = true;
          Unit = "nix-optimise.service";
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
  };
}
