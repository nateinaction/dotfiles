# Nix sets a long $TMPDIR that pushes zellij's Unix socket path (which
# includes the session name) past the ~103-byte kernel limit on macOS,
# causing zellij to silently fail to bind and die with no error output.
# Use a short per-user 0700 socket dir instead of a shared /tmp/zellij path.
set -gx ZELLIJ_SOCKET_DIR "/tmp/z-"(id -u)
mkdir -p -m 700 $ZELLIJ_SOCKET_DIR
