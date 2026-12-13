#!/usr/bin/env bash
# The notification bell (mako): a bell with how many notifications wait in mako's history (dim when none),
# or a crossed bell while Do Not Disturb is on.
#   notifications.sh           status, as waybar JSON
#   notifications.sh restore   bring back the latest notification (same as Super+N)
#   notifications.sh dnd       toggle Do Not Disturb (mako mode "do-not-disturb")
#   notifications.sh clear     forget every waiting notification
set -u
refresh() { pkill -RTMIN+8 -x waybar; }

case "${1:-}" in
    restore) makoctl restore; refresh; exit 0 ;;
    dnd)     makoctl mode -t do-not-disturb >/dev/null; refresh; exit 0 ;;
    clear)
        for _ in $(seq 50); do
            makoctl history | grep -q '^Notification' || break
            makoctl restore
        done
        makoctl dismiss --all --no-history
        refresh; exit 0 ;;
esac

count=$(makoctl history 2>/dev/null | grep -c '^Notification')
dnd=0; makoctl mode 2>/dev/null | grep -qx do-not-disturb && dnd=1

if (( dnd )); then
    text=$'\uf1f6'; class=dnd; tip="Do Not Disturb is on"
else
    text=$'\uf0f3'; class=empty; tip="No notifications"
fi
# Maple Mono's bells extend past one character cell. Reserve the next cell even without a count.
text+=$'\u00a0'
if (( count > 0 )); then
    text+=$count; [ "$class" = empty ] && class=waiting
    tip="$count waiting"
fi
tip="$tip\n\nclick: show latest · right: Do Not Disturb · middle: clear"
printf '{"text": "%s", "tooltip": "%s", "class": "%s"}\n' "$text" "$tip" "$class"
