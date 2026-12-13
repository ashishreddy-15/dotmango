#!/usr/bin/env bash
# Quick settings menu: toggles stay open with the same row selected; Left returns from a submenu to Settings.
# Supports MENU_CHOICE (run one action without fuzzel), MENU_SUBCHOICE (for warmth or agent usage), MENU_DRY_RUN=1.
MENU_APP="Settings"
. "$(dirname "$0")/lib.sh"
. "${XDG_CONFIG_HOME:-$HOME/.config}/mango/scripts/lib.sh"

# Keep arrow navigation local to Settings. Ctrl+B/F still move the search cursor.
back_keys=(--override=key-bindings.cursor-left=Control+b
           --override=key-bindings.custom-1=Left)
select_keys=(--override=key-bindings.cursor-right=Control+f
             "--override=key-bindings.execute=Return KP_Enter Control+y Right")

if [[ -z "${MENU_CHOICE:-}" ]] && menu_running; then
    pkill -x fuzzel
    exit 0
fi

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

# Left is Fuzzel's custom-1 action (status 10). All other dismissals close Settings.
submenu_dismissed() {
    if (( $1 != 10 )); then
        exit 0
    fi
}

run_cmd() {
    if [[ "${MENU_DRY_RUN:-0}" == "1" ]]; then
        printf '%s\n' "$*"
        return 0
    fi
    "$@" >/dev/null
}

gather_state() {
    (nmcli radio wifi > "$tmp_dir/wifi" 2>/dev/null || true) &
    ({ rfkill -n -o SOFT,HARD list bluetooth 2>/dev/null; echo "---"; bluetoothctl show 2>/dev/null; } > "$tmp_dir/bt" || true) &
    (makoctl mode > "$tmp_dir/mako" 2>/dev/null || true) &
    (powerprofilesctl get > "$tmp_dir/power" 2>/dev/null || true) &
    if [[ -x "$SESSION_SCRIPTS/nightlight.sh" ]]; then
        ("$SESSION_SCRIPTS/nightlight.sh" status > "$tmp_dir/nl" 2>/dev/null || true) &
    fi
    wait

    local raw
    raw=$(<"$tmp_dir/wifi")
    raw=${raw//$'\n'/}
    [[ "$raw" == "enabled" ]] && wifi_val="on" || wifi_val="off"

    bt_has_ctrl=0
    bt_blocked=0
    bt_powered=0
    local in_btctl=0 line
    while IFS= read -r line; do
        if [[ "$line" == "---" ]]; then
            in_btctl=1
            continue
        fi
        if (( ! in_btctl )); then
            [[ " $line " == *" blocked "* ]] && bt_blocked=1
        else
            if [[ "$line" == *"Powered:"* ]]; then
                bt_has_ctrl=1
                [[ "$line" == *"Powered: yes"* ]] && bt_powered=1
            fi
        fi
    done < "$tmp_dir/bt"
    if (( bt_has_ctrl && bt_powered && ! bt_blocked )); then
        bt_val="on"
    else
        bt_val="off"
    fi

    local mako_modes
    mako_modes=$(<"$tmp_dir/mako")
    if [[ $'\n'"$mako_modes"$'\n' == *$'\ndo-not-disturb\n'* ]]; then
        dnd_val="on"
    else
        dnd_val="off"
    fi

    if [[ -x "$SESSION_SCRIPTS/nightlight.sh" ]]; then
        nl_avail=1
        nl_state="off"
        nl_kelvin="4000"
        if [[ -s "$tmp_dir/nl" ]]; then
            read -r nl_state nl_kelvin < "$tmp_dir/nl"
            nl_state=${nl_state:-off}
            nl_kelvin=${nl_kelvin:-4000}
        fi
    else
        nl_avail=0
        nl_state="unavailable"
        nl_kelvin=""
    fi

    awake_val=$(state_get awake off)

    power_val=$(<"$tmp_dir/power")
    power_val=${power_val//$'\n'/}
}

build_rows() {
    keys=()
    lines=()
    add_row() {
        keys+=("$1")
        lines+=("$(row "$2" "$3" "${4:-}")"$'\t'"$1")
    }

    add_row "wifi"       $'\uf1eb' "Wi-Fi"              "$wifi_val"
    add_row "bluetooth"  $'\uf293' "Bluetooth"          "$bt_val"
    add_row "dnd"        $'\uf1f6' "Do Not Disturb"     "$dnd_val"
    add_row "nightlight" $'\uf186' "Night light"        "$nl_state"
    if (( nl_avail )); then
        add_row "warmth" $'\uf185' "Warmth"             "${nl_kelvin} K"
    else
        add_row "warmth" $'\uf185' "Warmth"             "unavailable"
    fi
    add_row "awake"      $'\uf0f4' "Keep awake"         "$awake_val"
    if [[ -n "$power_val" ]]; then
        add_row "power"  $'\uf0e7' "Power profile"      "$power_val"
    fi
    add_row "usage"      $'\uf080' "AI agent usage"
}

# Run as the menu's input producer so a cold lookup can finish after Fuzzel opens.
agent_usage_rows() (
    local agent=$1 directory="${XDG_CACHE_HOME:-$HOME/.cache}/dotmango/agent-usage"
    local cache updated usage model window value reset local_reset
    shift
    umask 077
    cache="$directory/$agent"
    if mkdir -p "$directory" && exec 9>"$cache.lock" && flock -x 9; then
        updated=$(stat -c %Y "$cache" 2>/dev/null) || updated=0
        if [[ -s $cache ]] && (( EPOCHSECONDS >= updated && EPOCHSECONDS - updated < 300 )); then
            cat "$cache"
            return
        fi
    else
        cache=""
    fi

    if ! usage=$(NO_COLOR=1 timeout -k 1 15 "$@" 2>/dev/null) || [[ -z $usage ]]; then
        if [[ -n $cache && -s $cache ]]; then
            printf 'Refresh failed · last updated %s\n' "$(date -r "$cache" '+%b %-d, %-I:%M %p %Z')"
            cat "$cache"
        else
            printf 'Usage unavailable. Check sign-in and connection.\n'
        fi
        return
    fi
    if [[ $agent == agy ]]; then
        usage=$(while IFS=$'\t' read -r model window value reset; do
            if [[ -z $value ]]; then
                printf '%s\n' "$model"
                continue
            fi
            [[ $value == *% ]] && value+=" left"
            if [[ -n $reset ]]; then
                local_reset=$(date -d "$reset" '+%a, %b %-d at %-I:%M %p %Z' 2>/dev/null) || local_reset=$reset
                reset=" · resets $local_reset"
            fi
            printf '%s · %s · %s%s\n' "$model" "${window% Limit Remaining}" "$value" "$reset"
        done <<< "$usage")
    fi
    if [[ -n $cache ]]; then
        printf '%s\n' "$usage" > "$cache.new" && mv -f "$cache.new" "$cache"
    fi
    printf '%s\n' "$usage"
)

agent_usage_section() {
    local agent=$1 label=$2 usage
    shift 2
    if [[ ${MENU_DRY_RUN:-0} == 1 ]]; then
        usage="$*"
    elif command -v "$agent" >/dev/null; then
        usage=$(agent_usage_rows "$agent" "$@")
    else
        usage="$agent is not installed"
    fi
    if [[ -n ${MENU_SUBCHOICE:-} ]]; then
        printf '%s\n' "$usage"
        return
    fi
    printf '%s\n  %s\n' "$label" "${usage//$'\n'/$'\n  '}"
}

agent_usage_submenu() {
    local PATH="$PATH:$HOME/.local/bin"
    local helper="$(dirname "$(realpath "$0")")/codex-usage.py"
    # Keep single-agent output available for scripted callers.
    local subchoice=${MENU_SUBCHOICE:-}
    case "${subchoice,,}" in
        agy) agent_usage_section agy agy agy usage; return ;;
        codex) agent_usage_section codex Codex python3 "$helper"; return ;;
        "") ;;
        *) return 2 ;;
    esac
    if [[ ${MENU_DRY_RUN:-0} == 1 ]]; then
        agent_usage_section agy agy agy usage
        agent_usage_section codex Codex python3 "$helper"
        return
    fi
    menu "AI agent usage" "${back_keys[@]}" --placeholder="Account quota" --only-match --width=80 --lines=10 < <(
        agent_usage_section agy agy agy usage &
        agent_usage_section codex Codex python3 "$helper" &
        wait
    ) >/dev/null || submenu_dismissed "$?"
}

warmth_submenu() {
    if (( ! nl_avail )); then
        notify "Night light" "Night light is unavailable"
        return 0
    fi
    local presets=(2500 3000 3500 4000 4500 5000 5500 6000 6500)
    local pick
    if [[ -n "${MENU_SUBCHOICE:-}" ]]; then
        pick="$MENU_SUBCHOICE"
    else
        local sub_lines=() idx=0 i=0 k mark
        for k in "${presets[@]}"; do
            mark=""
            [[ "$k" == "$nl_kelvin" ]] && { idx=$i; mark="current"; }
            sub_lines+=("$(row $'\uf185' "${k} K" "$mark")"$'\t'"$k")
            ((i++))
        done
        pick=$(printf '%s\n' "${sub_lines[@]}" | menu "Warmth" "${back_keys[@]}" "${select_keys[@]}" --with-nth=1 --match-nth=1 --accept-nth=2 --only-match --lines="${#sub_lines[@]}" --select-index="$idx") || { submenu_dismissed "$?"; return 0; }
    fi
    run_cmd "$SESSION_SCRIPTS/nightlight.sh" set "$pick"
}

handle_choice() {
    case "$1" in
        wifi)
            if [[ "$wifi_val" == "on" ]]; then
                run_cmd nmcli radio wifi off
            else
                run_cmd nmcli radio wifi on
            fi
            ;;
        bluetooth)
            if [[ "$bt_val" == "on" ]]; then
                run_cmd bluetoothctl power off
            else
                if (( bt_blocked )); then
                    run_cmd rfkill unblock bluetooth
                fi
                if (( bt_has_ctrl )) || [[ "${MENU_DRY_RUN:-0}" == "1" ]]; then
                    run_cmd bluetoothctl power on
                else
                    notify "Bluetooth" "No controller available"
                fi
            fi
            ;;
        dnd)
            run_cmd makoctl mode -t do-not-disturb
            bar_refresh 8
            ;;
        nightlight)
            if (( nl_avail )); then
                run_cmd "$SESSION_SCRIPTS/nightlight.sh" toggle
            else
                notify "Night light" "Night light is unavailable"
            fi
            ;;
        usage)
            agent_usage_submenu
            ;;
        warmth)
            warmth_submenu
            ;;
        awake)
            run_cmd "$SESSION_SCRIPTS/awake.sh" toggle
            ;;
        power)
            local next
            case "$power_val" in
                power-saver) next="balanced" ;;
                balanced)    next="performance" ;;
                *)           next="power-saver" ;;
            esac
            run_cmd powerprofilesctl set "$next"
            ;;
        *)
            printf 'Unknown choice: %s\n' "$1" >&2
            return 2
            ;;
    esac
    return 0
}

resolve_menu_choice() {
    case "${1,,}" in
        wifi|wi-fi)                  printf 'wifi' ;;
        bluetooth|bt)                printf 'bluetooth' ;;
        dnd|"do not disturb")        printf 'dnd' ;;
        nightlight|"night light")    printf 'nightlight' ;;
        usage|"ai agent usage")      printf 'usage' ;;
        warmth)                      printf 'warmth' ;;
        awake|"keep awake")          printf 'awake' ;;
        power|"power profile")       printf 'power' ;;
        *)                           printf '%s' "$1" ;;
    esac
}

if [[ -n "${MENU_CHOICE:-}" ]]; then
    gather_state
    build_rows
    choice=$(resolve_menu_choice "$MENU_CHOICE")
    handle_choice "$choice" || exit $?
    exit 0
fi

selected_idx=0
while true; do
    gather_state
    build_rows
    choice=$(printf '%s\n' "${lines[@]}" | menu "Settings" "${back_keys[@]}" "${select_keys[@]}" --with-nth=1 --match-nth=1 --accept-nth=2 --only-match --lines="${#lines[@]}" --select-index="$selected_idx") || exit 0
    for i in "${!keys[@]}"; do
        if [[ "${keys[$i]}" == "$choice" ]]; then
            selected_idx=$i
            break
        fi
    done
    handle_choice "$choice" || break
done
