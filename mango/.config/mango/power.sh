#!/usr/bin/env bash
set -eu
action=$(printf '%s\n' Lock Suspend 'Log out' Reboot 'Shut down' | fuzzel --dmenu --prompt='Session > ') || exit 0
case "$action" in
    Lock) exec swaylock -c 111111 ;;
    Suspend) exec systemctl suspend ;;
    'Log out') exec mmsg dispatch quit ;;
    Reboot) exec systemctl reboot ;;
    'Shut down') exec systemctl poweroff ;;
esac
