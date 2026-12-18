#!/usr/bin/env bash
# Minimal wallpaper + OKLCH accent theme controller for dotmango.
set -u

SCRIPT_DIR=$(dirname "$(realpath "$0")")
REPO_DIR=$(realpath "$SCRIPT_DIR/../../../.." 2>/dev/null || printf '%s' "$HOME/dotmango")
[[ -d "$REPO_DIR/wallpapers" ]] || REPO_DIR="$HOME/dotmango"

THEME_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/dotmango/theme"
CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/dotmango-theme.lock"

session_alive() {
    [[ -n ${WAYLAND_DISPLAY:-} && -S "${XDG_RUNTIME_DIR:-/run/user/$UID}/$WAYLAND_DISPLAY" ]]
}

pretty_name() {
    local path=${1:-}
    if [[ -z $path || $path == "none" ]]; then
        printf 'Solid Carbon'
        return
    fi
    local base=${path##*/}
    base=${base%.*}
    if [[ $base =~ ^[0-9]+[-_\ ]+(.*)$ ]]; then
        base=${BASH_REMATCH[1]}
    fi
    base=${base//-/ }
    base=${base//_/ }
    local -a words=() out=()
    read -ra words <<< "$base"
    local w
    for w in "${words[@]}"; do
        [[ -n $w ]] || continue
        out+=("${w^}")
    done
    printf '%s' "${out[*]:-$base}"
}

discover_wallpapers() {
    local -a dirs=("$REPO_DIR/wallpapers" "${XDG_PICTURES_DIR:-$HOME/Pictures}/Wallpapers")
    local -a seen=() files=()
    local d real s dup f ext

    for d in "${dirs[@]}"; do
        [[ -d $d ]] || continue
        real=$(realpath "$d" 2>/dev/null) || continue
        dup=0
        for s in "${seen[@]}"; do
            [[ $s == "$real" ]] && { dup=1; break; }
        done
        (( dup )) && continue
        seen+=("$real")

        while IFS= read -r -d '' f; do
            ext=${f##*.}
            case "${ext,,}" in
                jpg|jpeg|png|webp) files+=("$f") ;;
            esac
        done < <(find -L "$real" -maxdepth 1 -type f -print0 2>/dev/null | sort -z)
    done

    if (( ${#files[@]} > 0 )); then
        printf '%s\n' "${files[@]}"
    fi
}

load_palette_from_script() {
    local mode=$1 path=${2:-}
    local out k v
    if [[ $mode == "default" ]]; then
        out=$(python3 "$SCRIPT_DIR/theme-accent.py" --default) || return 1
    else
        out=$(python3 "$SCRIPT_DIR/theme-accent.py" extract "$path") || return 1
    fi
    while IFS='=' read -r k v; do
        case "$k" in
            ACCENT)       ACCENT=$v ;;
            ACCENT_LIFT)  ACCENT_LIFT=$v ;;
            ACCENT_TERM)  ACCENT_TERM=$v ;;
            ACCENT_LIGHT) ACCENT_LIGHT=$v ;;
            BAR_TONE)     BAR_TONE=$v ;;
        esac
    done <<< "$out"
}

atomic_write() {
    local dest=$1
    local tmp="$dest.new.$BASHPID"
    cat > "$tmp" && mv -f "$tmp" "$dest"
}

write_snippets() {
    mkdir -p "$THEME_DIR" || return 1
    local hex=${ACCENT#\#}
    local hex_lift=${ACCENT_LIFT#\#}
    local hex_term=${ACCENT_TERM#\#}
    local hex_light=${ACCENT_LIGHT#\#}
    local bar_tone=${BAR_TONE:-dark}

    {
        printf 'WALLPAPER=%q\n' "$WALLPAPER"
        printf 'WALLPAPER_NAME=%q\n' "$WALLPAPER_NAME"
        printf 'ACCENT=%q\n' "$ACCENT"
        printf 'ACCENT_LIFT=%q\n' "$ACCENT_LIFT"
        printf 'ACCENT_TERM=%q\n' "$ACCENT_TERM"
        printf 'ACCENT_LIGHT=%q\n' "$ACCENT_LIGHT"
        printf 'BAR_TONE=%q\n' "$bar_tone"
    } | atomic_write "$THEME_DIR/theme.env"

    {
        printf 'focus_color=0x%sff\n' "$hex_lift"
        printf 'split_color=0x%sff\n' "$hex"
        printf 'drop_color=0x%s55\n' "$hex"
        printf 'maximized_screen_color=0x%sff\n' "$hex_lift"
        printf 'scratchpad_color=0x%sff\n' "$hex_lift"
        printf 'global_color=0x%sff\n' "$hex_lift"
        printf 'overlay_color=0x%sff\n' "$hex_lift"
    } | atomic_write "$THEME_DIR/mango.conf"

    {
        printf '[colors-dark]\n'
        printf 'cursor=111111 %s\n' "$hex"
        printf 'urls=%s\n' "$hex"
        printf 'regular4=%s\n' "$hex_term"
        printf 'bright4=%s\n\n' "$hex_lift"
        printf '[colors-light]\n'
        printf 'cursor=ececea %s\n' "$hex_light"
        printf 'urls=%s\n' "$hex_light"
        printf 'regular4=%s\n' "$hex_light"
        printf 'bright4=%s\n' "$hex_light"
    } | atomic_write "$THEME_DIR/foot.ini"

    {
        printf '[colors]\n'
        printf 'match=%sff\n' "$hex"
        printf 'selection-match=%sff\n' "$hex_lift"
        printf 'border=%sff\n' "$hex"
    } | atomic_write "$THEME_DIR/fuzzel-launcher.ini"

    {
        printf '[colors]\n'
        printf 'match=%sff\n' "$hex"
        printf 'selection-match=%sff\n' "$hex_lift"
    } | atomic_write "$THEME_DIR/fuzzel-menu.ini"

    {
        printf 'border-color=#%s\n' "$hex"
    } | atomic_write "$THEME_DIR/mako.conf"

    {
        printf 'return {\n'
        printf '  accent = "#%s",\n' "$hex"
        printf '  keyword = "#%s",\n' "$hex_lift"
        printf '  light_accent = "#%s",\n' "$hex_light"
        printf '  light_keyword = "#%s",\n' "$hex_light"
        printf '}\n'
    } | atomic_write "$THEME_DIR/accent.lua"

    {
        printf 'color=111111\n'
        printf 'inside-color=141414\n'
        printf 'ring-color=262626\n'
        printf 'line-color=111111\n'
        printf 'text-color=adb0b3\n'
        printf 'key-hl-color=%s\n' "$hex"
        printf 'bs-hl-color=a8976f\n'
        printf 'separator-color=111111\n'
        printf 'inside-ver-color=141414\n'
        printf 'ring-ver-color=%s\n' "$hex"
        printf 'text-ver-color=d0d3d6\n'
        printf 'inside-wrong-color=141414\n'
        printf 'ring-wrong-color=a67a7e\n'
        printf 'text-wrong-color=a67a7e\n'
        printf 'inside-clear-color=141414\n'
        printf 'ring-clear-color=a8976f\n'
        printf 'text-clear-color=adb0b3\n\n'
        printf 'indicator-radius=100\n'
        printf 'indicator-thickness=6\n\n'
        printf 'font=Maple Mono NF\n'
        printf 'font-size=18\n'
    } | atomic_write "$THEME_DIR/swaylock.conf"

    {
        printf '@define-color accent #%s;\n' "$hex"
        printf '@define-color accent_lift #%s;\n' "$hex_lift"
        printf '@define-color accent_light #%s;\n' "$hex_light"
        if [[ $bar_tone == "light" ]]; then
            printf '@define-color bar_text #1c2026;\n'
            printf '@define-color bar_bright #0d1014;\n'
            printf '@define-color bar_dim rgba(28, 32, 38, 0.56);\n'
            printf '@define-color bar_accent #%s;\n' "$hex_light"
            printf '@define-color bar_hover rgba(0, 0, 0, 0.09);\n'
            printf '@define-color bar_shadow rgba(255, 255, 255, 0.45);\n'
            printf '@define-color bar_ok #2f6349;\n'
            printf '@define-color bar_warn #80631a;\n'
            printf '@define-color bar_err #95434a;\n'
        else
            printf '@define-color bar_text #c8ccd0;\n'
            printf '@define-color bar_bright #eef0f2;\n'
            printf '@define-color bar_dim rgba(200, 204, 208, 0.58);\n'
            printf '@define-color bar_accent #%s;\n' "$hex_lift"
            printf '@define-color bar_hover alpha(@accent_lift, 0.16);\n'
            printf '@define-color bar_shadow rgba(0, 0, 0, 0.85);\n'
            printf '@define-color bar_ok #7d9889;\n'
            printf '@define-color bar_warn #a8976f;\n'
            printf '@define-color bar_err #a67a7e;\n'
        fi
    } | atomic_write "$THEME_DIR/accent.css"

    local app
    for app in waybar gtk-3.0 gtk-4.0; do
        if [[ -d "$CFG_DIR/$app" ]]; then
            atomic_write "$CFG_DIR/$app/accent.css" < "$THEME_DIR/accent.css"
        fi
    done
}

apply_wallpaper() {
    local path=${1:-}
    session_alive || return 0

    if [[ -n $path && -f $path ]]; then
        swaybg -i "$path" -m fill >/dev/null 2>&1 9>&- &
        local new_pid=$!
        sleep 0.12
        local pid
        while IFS= read -r pid; do
            [[ -n $pid && $pid != "$new_pid" ]] && kill "$pid" 2>/dev/null || true
        done < <(pgrep -u "$UID" -x swaybg 2>/dev/null || true)
    else
        pkill -u "$UID" -x swaybg 2>/dev/null || true
    fi
}

reload_live() {
    session_alive || return 0

    mmsg dispatch reload_config >/dev/null 2>&1 || true
    if pgrep -u "$UID" -x waybar >/dev/null 2>&1; then
        pkill -USR2 -x waybar 2>/dev/null || true
    fi
    if pgrep -u "$UID" -x mako >/dev/null 2>&1; then
        makoctl reload >/dev/null 2>&1 || true
    fi
    python3 "$SCRIPT_DIR/theme-accent.py" update-foot "$ACCENT" "$ACCENT_TERM" "$ACCENT_LIFT" 2>/dev/null || true

    local sock
    for sock in "${XDG_RUNTIME_DIR:-/run/user/$UID}"/nvim.*.0; do
        [[ -S $sock ]] || continue
        ( timeout 0.4 nvim --server "$sock" --remote-expr "v:lua.vim.g.colors_name == 'mono' ? execute('colorscheme mono') : ''" >/dev/null 2>&1 9>&- || true ) &
    done
}

resolve_target() {
    local target=${1:-}
    if [[ -z $target || ${target,,} == "none" || ${target,,} == "solid carbon" ]]; then
        printf 'none'
        return 0
    fi
    if [[ -f $target ]]; then
        realpath "$target"
        return 0
    fi
    local f name
    while IFS= read -r f; do
        [[ -n $f ]] || continue
        if [[ ${f##*/} == "$target" ]]; then
            printf '%s' "$f"
            return 0
        fi
        name=$(pretty_name "$f")
        if [[ ${name,,} == "${target,,}" ]]; then
            printf '%s' "$f"
            return 0
        fi
    done < <(discover_wallpapers)
    return 1
}

apply_target() {
    local target=$1
    local resolved
    resolved=$(resolve_target "$target") || {
        printf 'Unknown wallpaper: %s\n' "$target" >&2
        return 1
    }

    if [[ $resolved == "none" ]]; then
        WALLPAPER=""
        WALLPAPER_NAME="Solid Carbon"
        load_palette_from_script default
    else
        WALLPAPER=$resolved
        WALLPAPER_NAME=$(pretty_name "$resolved")
        load_palette_from_script extract "$resolved"
    fi

    write_snippets
    apply_wallpaper "$WALLPAPER"
    reload_live
}

cmd_init() {
    WALLPAPER=""
    WALLPAPER_NAME="Solid Carbon"
    if [[ -f "$THEME_DIR/theme.env" ]]; then
        # shellcheck disable=SC1091
        . "$THEME_DIR/theme.env"
    fi
    if [[ -z ${ACCENT:-} || -z ${ACCENT_LIFT:-} || -z ${ACCENT_TERM:-} || -z ${ACCENT_LIGHT:-} || -z ${BAR_TONE:-} ]]; then
        if [[ -n ${WALLPAPER:-} && -f $WALLPAPER ]]; then
            WALLPAPER_NAME=$(pretty_name "$WALLPAPER")
            load_palette_from_script extract "$WALLPAPER"
        else
            WALLPAPER=""
            WALLPAPER_NAME="Solid Carbon"
            load_palette_from_script default
        fi
    fi
    write_snippets
}

cmd_set() {
    local target=${1:-}
    [[ -n $target ]] || { printf 'Usage: %s set <wallpaper|none>\n' "$0" >&2; return 2; }
    exec 9>"$LOCK_FILE" && flock -x 9
    apply_target "$target"
}

cmd_cycle() {
    local dir=$1
    exec 9>"$LOCK_FILE" && flock -x 9

    local -a list=()
    local f
    while IFS= read -r f; do
        [[ -n $f ]] && list+=("$f")
    done < <(discover_wallpapers)

    if (( ${#list[@]} == 0 )); then
        apply_target none
        return
    fi

    local cur=""
    if [[ -f "$THEME_DIR/theme.env" ]]; then
        # shellcheck disable=SC1091
        . "$THEME_DIR/theme.env"
        cur=${WALLPAPER:-}
    fi

    local cur_real="" idx=-1 i
    [[ -n $cur ]] && cur_real=$(realpath "$cur" 2>/dev/null || printf '%s' "$cur")
    for i in "${!list[@]}"; do
        if [[ $(realpath "${list[$i]}" 2>/dev/null || printf '%s' "${list[$i]}") == "$cur_real" ]]; then
            idx=$i
            break
        fi
    done

    local next_idx=0
    if (( idx >= 0 )); then
        if [[ $dir == "next" ]]; then
            next_idx=$(( (idx + 1) % ${#list[@]} ))
        else
            next_idx=$(( (idx - 1 + ${#list[@]}) % ${#list[@]} ))
        fi
    elif [[ $dir == "prev" ]]; then
        next_idx=$(( ${#list[@]} - 1 ))
    fi

    apply_target "${list[$next_idx]}"
}

cmd_restore() {
    exec 9>"$LOCK_FILE" && flock -x 9
    if [[ -f "$THEME_DIR/theme.env" ]]; then
        WALLPAPER=""
        WALLPAPER_NAME="Solid Carbon"
        # shellcheck disable=SC1091
        . "$THEME_DIR/theme.env"
        if [[ -n ${WALLPAPER:-} && -f $WALLPAPER ]]; then
            apply_target "$WALLPAPER"
        else
            apply_target none
        fi
        return
    fi

    local first=""
    first=$(discover_wallpapers | head -n 1 || true)
    if [[ -n $first ]]; then
        apply_target "$first"
    else
        apply_target none
    fi
}

cmd_list() {
    local cur=""
    if [[ -f "$THEME_DIR/theme.env" ]]; then
        # shellcheck disable=SC1091
        . "$THEME_DIR/theme.env"
        cur=${WALLPAPER:-}
    fi
    local cur_real=""
    [[ -n $cur ]] && cur_real=$(realpath "$cur" 2>/dev/null || printf '%s' "$cur")

    local f real mark
    while IFS= read -r f; do
        [[ -n $f ]] || continue
        real=$(realpath "$f" 2>/dev/null || printf '%s' "$f")
        mark=""
        [[ -n $cur_real && $real == "$cur_real" ]] && mark="current"
        printf '%s\t%s\t%s\n' "$f" "$(pretty_name "$f")" "$mark"
    done < <(discover_wallpapers)

    mark=""
    [[ -z $cur_real ]] && mark="current"
    printf 'none\tSolid Carbon\t%s\n' "$mark"
}

cmd_current() {
    WALLPAPER_NAME="Solid Carbon"
    if [[ -f "$THEME_DIR/theme.env" ]]; then
        # shellcheck disable=SC1091
        . "$THEME_DIR/theme.env"
    fi
    printf '%s\n' "${WALLPAPER_NAME:-Solid Carbon}"
}

case "${1:-}" in
    init)    cmd_init ;;
    set)     shift; cmd_set "${1:-}" ;;
    next)    cmd_cycle next ;;
    prev)    cmd_cycle prev ;;
    restore) cmd_restore ;;
    list)    cmd_list ;;
    current) cmd_current ;;
    fetch)   python3 "$SCRIPT_DIR/theme-accent.py" fetch "$REPO_DIR/wallpapers" ;;
    *)
        printf 'Usage: %s {init|set <target>|next|prev|restore|list|current|fetch}\n' "$0" >&2
        exit 2
        ;;
esac
