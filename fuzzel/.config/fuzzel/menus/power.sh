#!/usr/bin/env bash
# Power menu (Super+X): lock, log out, suspend, reboot, shut down.
# Supports MENU_DRY_RUN=1 (print command instead of executing), MENU_CHOICE, and MENU_CONFIRM.

. "$(dirname "$0")/lib.sh"

if [[ -z "${MENU_CHOICE:-}" ]] && menu_running; then
    pkill -x fuzzel
    exit 0
fi

run_cmd() {
    if [[ "${MENU_DRY_RUN:-0}" == "1" ]]; then
        printf '%s\n' "$*"
        return 0
    fi
    exec "$@"
}

confirm_action() {
    local prompt=$1 glyph=$2 label=$3
    if [[ -n "${MENU_CHOICE:-}" ]]; then
        case "${MENU_CONFIRM:-confirm}" in
            confirm|yes|y|"$label") return 0 ;;
            *) return 1 ;;
        esac
    fi
    local pick
    pick=$(
        {
            printf '%s\t%s\n' "$(row "$glyph" "$label")" "confirm"
            printf '%s\t%s\n' "$(row $'\uf00d' "Cancel")" "cancel"
        } | menu "$prompt" --with-nth=1 --accept-nth=2 --select-index=1 --lines=2 --only-match
    ) || return 1
    [[ "$pick" == "confirm" ]]
}

if [[ -n "${MENU_CHOICE:-}" ]]; then
    case "${MENU_CHOICE,,}" in
        lock|l) action="lock" ;;
        logout|"log out"|o) action="logout" ;;
        suspend|s) action="suspend" ;;
        reboot|r) action="reboot" ;;
        poweroff|"shut down"|shutdown|p) action="poweroff" ;;
        *) printf 'Unknown choice: %s\n' "$MENU_CHOICE" >&2; exit 1 ;;
    esac
else
    action=$(
        {
            printf '%s\t%s\t%s\n' "$(row $'\uf023' "Lock" "L")" "L" "lock"
            printf '%s\t%s\t%s\n' "$(row $'\uf2f5' "Log out" "O")" "O" "logout"
            printf '%s\t%s\t%s\n' "$(row $'\uf186' "Suspend" "S")" "S" "suspend"
            printf '%s\t%s\t%s\n' "$(row $'\uf01e' "Reboot" "R")" "R" "reboot"
            printf '%s\t%s\t%s\n' "$(row $'\uf011' "Shut down" "P")" "P" "poweroff"
        } | menu "Power" --with-nth=1 --match-nth=2 --accept-nth=3 --auto-select --only-match --lines=5
    ) || exit 0
fi

case "$action" in
    lock)
        run_cmd swaylock -f -c 111111
        ;;
    logout)
        confirm_action "Log out?" $'\uf2f5' "Log out" || exit 0
        run_cmd mmsg dispatch quit
        ;;
    suspend)
        run_cmd systemctl suspend
        ;;
    reboot)
        confirm_action "Reboot?" $'\uf01e' "Reboot" || exit 0
        run_cmd systemctl reboot
        ;;
    poweroff)
        confirm_action "Shut down?" $'\uf011' "Shut down" || exit 0
        run_cmd systemctl poweroff
        ;;
esac
