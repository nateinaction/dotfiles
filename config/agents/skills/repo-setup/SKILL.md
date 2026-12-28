---
name: repo-setup
description: Standard repository layout, CI, releases, and docs. Use when creating a repository, adding or aligning CI workflows or releases, or writing its README, AGENTS.md, ADRs, or other repo docs.
---

# Repository setup

An existing repo's conventions win; add what is missing and ask before replacing
anything. A shared repo already on pre-commit and a Makefile keeps them.

## Layout

```text
flake.nix  flake.lock  .envrc     dev shell, hooks, checks
AGENTS.md                         what an agent can't find by looking
README.md  LICENSE  .gitignore
_typos.toml  renovate.json  .releaserc.json
.github/workflows/                ci.yaml, pr-title.yaml, nightly.yaml
docs/  GLOSSARY.md                 see references/docs.md
.github/CODEOWNERS
scripts/                          anything CI runs that is longer than a line
```

Ask which license, or whether the repo is private, rather than picking one.

## Steps

1. **Dev shell and hooks:** load the `nix-flake` skill.

2. **Language:** load the `rust-setup` or `go` skill.

3. **Workflows and releases:** copy [assets/ci.yaml](assets/ci.yaml) and
   [assets/pr-title.yaml](assets/pr-title.yaml) to `.github/workflows/`, and
   [assets/releaserc.json](assets/releaserc.json) to `.releaserc.json`.
   For dependency updates, load the `renovate` skill.
   Read [references/ci.md](references/ci.md) before adding or changing a job.

4. **Docs:** write them per [references/docs.md](references/docs.md).

5. **GitHub settings:** these change the shared repo, so show the user and get
   approval first. Create the `main` ruleset requiring CI checks before enabling
   auto-merge (add any language jobs, such as `deny` or `go`, to
   `required_status_checks`), otherwise Renovate auto-merges untested; then set
   squash merges titled from the PR (the release job reads them), auto-merge,
   and automatic head branch deletion:

   ```sh
   gh api -X POST "repos/{owner}/{repo}/rulesets" --input - <<'EOF'
   {
     "name": "main",
     "target": "branch",
     "enforcement": "active",
     "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
     "rules": [
       {
         "type": "required_status_checks",
         "parameters": {
           "strict_required_status_checks_policy": false,
           "required_status_checks": [
             { "context": "lint" },
             { "context": "check" },
             { "context": "conventional-title" }
           ]
         }
       }
     ]
   }
   EOF

   gh api -X PATCH "repos/{owner}/{repo}" -F allow_squash_merge=true \
     -F allow_merge_commit=false -F allow_rebase_merge=false \
     -f squash_merge_commit_title=PR_TITLE -F allow_auto_merge=true \
     -F delete_branch_on_merge=true
   ```

Done when `nix flake check` passes locally, every file above that applies
exists, and the `main` ruleset is active before auto-merge is enabled.
