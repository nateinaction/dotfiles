#!/bin/sh
# Trigger KWin's Overview effect in a directional (macOS Mission Control) way:
#   open  - activate Overview only when it is not already active
#   close - deactivate Overview only when it is currently active
#
# KWin 6.8 hardcodes the built-in Overview touchpad gesture to 4 fingers while
# natively handling 3-finger horizontal virtual desktop swipes. Invoked by
# libinput-gestures for 3-finger vertical swipes so swipe-up opens workspaces
# and swipe-down dismisses them without interfering with horizontal swipes.
set -eu

if [ "$#" -ne 1 ]; then
    echo "Usage: $0 <open|close>" >&2
    exit 2
fi

action=$1
case "$action" in
    open|close) ;;
    *)
        echo "kwin-overview-gesture: invalid action '$action' (expected 'open' or 'close')" >&2
        exit 2
        ;;
esac

gdbus_bin="${GDBUS_BIN:-gdbus}"

active_effects=$("$gdbus_bin" call \
    --session \
    --dest org.kde.KWin \
    --object-path /Effects \
    --method org.freedesktop.DBus.Properties.Get \
    org.kde.kwin.Effects \
    activeEffects)

case "$active_effects" in
    *"'overview'"*) is_active=1 ;;
    *) is_active=0 ;;
esac

if [ "$action" = "open" ] && [ "$is_active" -eq 0 ]; then
    "$gdbus_bin" call \
        --session \
        --dest org.kde.kglobalaccel \
        --object-path /component/kwin \
        --method org.kde.kglobalaccel.Component.invokeShortcut \
        Overview >/dev/null
elif [ "$action" = "close" ] && [ "$is_active" -eq 1 ]; then
    "$gdbus_bin" call \
        --session \
        --dest org.kde.kglobalaccel \
        --object-path /component/kwin \
        --method org.kde.kglobalaccel.Component.invokeShortcut \
        Overview >/dev/null
fi
