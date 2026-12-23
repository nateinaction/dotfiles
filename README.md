# Dotfiles

## Prerequisites

Install the following before running `chezmoi apply`:

- [Chezmoi](https://www.chezmoi.io/install/)
- [1Password CLI](https://www.1password.dev/cli/get-started#install)

## Work configuration

Some dotfiles include work-specific aliases, packages, and secrets that are
only applied on work machines. During `chezmoi init`, you will be prompted:

```text
Is this a work machine? (yes/no)
```

Answering **yes** prompts for employer-specific values (stored locally in
`~/.config/chezmoi/chezmoi.toml`, outside this public repo) and enables:

- **Aliases/Secrets** -- work-specific shell configs in `~/.config/fish/conf.d/`
- **Packages** -- additional Nix packages defined in `~/.config/user-packages/work.nix`
- **Agent skills & plugins** -- work Jira/Atlassian skill and internal Claude marketplace/plugins

To change the setting later, re-run:

```sh
chezmoi init
```
