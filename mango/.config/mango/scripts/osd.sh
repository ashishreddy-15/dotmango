#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

backlight_level() {
    local setting=() result percent
    case "$action" in
        status) ;;
        up)     setting=(set +5%) ;;
        down)   setting=(--min-value=1 set 5%-) ;;
        *)      setting=(set "$action") ;;
    esac
    result=$(brightnessctl -m -c backlight "${setting[@]}") || return
    IFS=, read -r _ _ _ percent _ <<< "$result"
    [[ $percent =~ ^[0-9]+%$ ]] || return 1
    printf '%s\n' "${percent%\%}"
}

ddc_level() {
    local connector bus result current max target
    local buses=()
    for connector in /sys/class/drm/card[0-9]*-"$output"; do
        [[ -L $connector/ddc && $(<"$connector/status") == connected ]] || continue
        bus=$(readlink -- "$connector/ddc") || continue
        [[ ${bus##*/} =~ ^i2c-([0-9]+)$ ]] && buses+=("${BASH_REMATCH[1]}")
    done
    if (( ${#buses[@]} != 1 )); then
        printf 'Cannot identify a DDC/CI bus for %s\n' "$output" >&2
        return 1
    fi
    bus=${buses[0]}

    result=$(ddcutil --bus "$bus" getvcp 10 --brief) || return
    [[ $result =~ [[:space:]]*VCP[[:space:]]+10[[:space:]]+C[[:space:]]+([0-9]+)[[:space:]]+([0-9]+)[[:space:]]*$ ]] || return 1
    current=$((10#${BASH_REMATCH[1]}))
    max=$((10#${BASH_REMATCH[2]}))
    (( max > 0 )) || return 1
    if [[ $action != status ]]; then
        case "$action" in
            up)   target=$((current + (max * 5 + 99) / 100)) ;;
            down) target=$((current - (max * 5 + 99) / 100)) ;;
            *)    target=$(((max * 10#${action%\%} + 50) / 100)) ;;
        esac
        (( target < 0 )) && target=0
        (( target > max )) && target=$max
        if (( target != current )); then
            ddcutil --bus "$bus" setvcp 10 "$target" >/dev/null || return
            current=$target
        fi
    fi
    printf '%s\n' "$(((current * 100 + max / 2) / max))"
}

show_osd() {
    notify-send -a dotmango-osd -e -t 1200 \
        -h string:x-canonical-private-synchronous:dotmango-osd "$@"
}

control=${1:?}
action=${2:?}
output=
if [[ $control == brightness ]]; then
    case "$action" in
        status|up|down|[0-9]%|[0-9][0-9]%|100%) ;;
        *) exit 2 ;;
    esac
    # Capture focus before waiting for a previous adjustment to finish.
    if monitors=$(mmsg get all-monitors); then
        output=$(python3 -c '
import json, sys
monitors = json.load(sys.stdin)
if isinstance(monitors, dict):
    monitors = monitors["monitors"]
print(next((m["name"] for m in monitors if m["active"]), ""))
' <<< "$monitors") || output=
    fi
fi

# Keep repeated key presses and feedback in order without blocking volume behind DDC/CI.
lock=dotmango-osd.lock
[[ $control == brightness ]] && lock=dotmango-brightness.lock
exec 9>"${XDG_RUNTIME_DIR:?}/$lock"
flock 9

case "$control" in
    brightness)
        label=Brightness
        level=
        case "$output" in
            eDP-*|LVDS-*|DSI-*) level=$(backlight_level) || level= ;;
            ?*)                 level=$(ddc_level) || level= ;;
        esac
        if [[ -z $level ]]; then
            [[ $action == status ]] || show_osd "No brightness"
            exit 1
        fi
        if [[ $action == status ]]; then
            printf '%s%%\n' "$level"
            exit 0
        fi
        ;;
    volume|mic)
        label=Volume
        device=@DEFAULT_AUDIO_SINK@
        if [[ $control == mic ]]; then
            label=Microphone
            device=@DEFAULT_AUDIO_SOURCE@
        fi
        case "$action" in
            up)   wpctl set-volume -l 1 "$device" 5%+ ;;
            down) wpctl set-volume "$device" 5%- ;;
            mute) wpctl set-mute "$device" toggle ;;
            *) exit 2 ;;
        esac
        result=$(wpctl get-volume "$device")
        if [[ $result == *'[MUTED]'* ]]; then
            level=0
            label+=" muted"
        else
            level=$(awk '$1 == "Volume:" && $2 ~ /^[0-9]+([.][0-9]+)?$/ {printf "%.0f", 100 * $2}' <<< "$result")
            [[ -n $level ]]
        fi
        ;;
    *) exit 2 ;;
esac

if [[ $label != *' muted' ]]; then label+="  ${level}%"; fi
show_osd -h "int:value:$((level > 100 ? 100 : level))" "$label"
