# Nix (multi-user daemon install) - macOS only
#
# On macOS, path_helper (/etc/paths.d) only exposes the default profile, and the
# nix-daemon profile script is only wired into bash, so fish never picks up the
# per-user profile. Put the Home Manager user profile on PATH here.
#
# Must load before the starship/zoxide/op snippets that invoke those binaries;
# "nix" sorts before them, so conf.d's alphabetical load order handles that.
#
# Source Nix's own fish integration first for NIX_PROFILES / NIX_SSL_CERT_FILE /
# XDG_DATA_DIRS (it has a re-entry guard, so it's a no-op where nix is already
# set up). It relies on `fish_add_path --global`, which on fish 4.x updates
# fish_user_paths but not $PATH in a fresh shell, so add the profile bins to
# PATH explicitly afterwards.
if test -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.fish
    source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.fish

    # Nix bins go *after* the system dirs so BSD userland (ls, cp, sed, ...) wins
    # over the GNU coreutils in the profile. Tools where the Nix build must beat
    # the Apple shim are symlinked into nix-first-bin, which goes first.
    # nix-daemon.fish put the profile bins at the front via fish_user_paths, so
    # drop them from both fish_user_paths and PATH before re-adding at the end.
    for nix_bin in /nix/var/nix/profiles/default/bin $HOME/.nix-profile/bin
        while set -l i (contains -i -- $nix_bin $fish_user_paths)
            set -e fish_user_paths[$i]
        end
        while set -l i (contains -i -- $nix_bin $PATH)
            set -e PATH[$i]
        end
        if test -d $nix_bin
            set -gx PATH $PATH $nix_bin
        end
    end

    set -l nix_first $HOME/.local/share/nix-first-bin
    if test -d $nix_first; and not contains $nix_first $PATH
        set -gx PATH $nix_first $PATH
    end
end
