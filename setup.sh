#!/usr/bin/env bash
# Run as the desktop user. Only package transactions need sudo.
set -Eeuo pipefail
cd -- "$(dirname -- "$(realpath -- "$0")")"
cfg=${XDG_CONFIG_HOME:-"$HOME/.config"}
state=${XDG_STATE_HOME:-"$HOME/.local/state"}/dotmango
mapfile -t packages < <(grep -E '^[a-z]' packages.txt)
apps=(mango waybar foot fuzzel mako fontconfig gtk-3.0 gtk-4.0 swaylock nvim zsh)
if [[ ${1:-} == link && ${2:-} == waybar ]]; then
    apps=(mango fuzzel waybar)
fi
mapfile -d '' -t files < <(
    for app in "${apps[@]}"; do
        find "$app/.config/$app" \( -type f -o -type l \) ! -name .gitignore ! -name '*.zwc' -print0
    done | sort -z
)

log() { printf '%(%F %T)T  %-6s  %s\n' -1 "$1" "$2"; }
fail() { log ERROR "$1" >&2; exit 1; }
trap 'log ERROR "Command failed at line $LINENO (status $?)" >&2' ERR

start_run() {
    (( EUID != 0 )) || fail "Run as your desktop user, without sudo."
    mkdir -p -- "$state"
    run=$(mktemp -d "$state/$(date +%F-%H%M%S)-XXXXXX")
    exec > >(tee -a "$run/setup.log") 2>&1
    log INFO "Logs and backups in $run"
}

backup() {
    local path=$1
    if [[ -e $cfg/$path || -L $cfg/$path ]]; then
        log BACKUP "$path"
        mkdir -p -- "$run/backup/$(dirname -- "$path")"
        cp -a -- "$cfg/$path" "$run/backup/$path"
    fi
}

stow_apps() {
    local app
    if [[ $cfg == "$HOME/.config" ]]; then
        stow --no-folding --ignore='\.zwc$' --verbose --dir="$PWD" --target="$HOME" "${apps[@]}" || return 1
    else
        for app in "${apps[@]}"; do
            stow --no-folding --ignore='\.zwc$' --verbose --dir="$PWD/$app" --target="$cfg" .config || return 1
        done
    fi
}

restore_links() {
    local path
    for path in "${moved[@]}"; do
        if [[ -L $cfg/$path && $cfg/$path -ef ${path%%/*}/.config/$path ]]; then
            unlink "$cfg/$path"
        fi
        mv -n -- "$run/backup/$path" "$cfg/$path"
    done
}

deploy() {
    local src path target parent
    local -a moved=()
    local -a legacy_paths=(
        waybar/menus/{apps,awake,clipboard,clipd,idle,launcher,lib,nightlight,power,settings}.sh
        waybar/menus/fuzzel.ini
        waybar/scripts/{notifications,recording}.sh
    )
    path=mango/scripts/spotlight.py
    if [[ -L $cfg/$path && $(realpath -m -- "$cfg/$path") == "$PWD/mango/.config/$path" ]]; then
        legacy_paths+=("$path")
    fi
    mkdir -p -- "$cfg"
    for src in "${files[@]}"; do
        path=${src#*/.config/}
        target=$cfg/$path
        [[ ! -d $target ]] || fail "Check conflicting directory at $target"
        parent=${target%/*}
        while [[ $parent != "$cfg" ]]; do
            if [[ -L $parent || ( -e $parent && ! -d $parent ) ]]; then
                fail "Check conflicting parent at $parent"
            fi
            parent=${parent%/*}
        done
    done

    # Archive the old locations so a migration can be rolled back on failure.
    trap 'restore_links; exit 1' ERR
    for path in "${legacy_paths[@]}"; do
        target=$cfg/$path
        [[ ! -L $cfg/waybar && ! -L ${target%/*} ]] || continue
        if [[ -f $target || -L $target ]]; then
            log BACKUP "$path"
            mkdir -p "$run/backup/${path%/*}"
            mv -- "$target" "$run/backup/$path"
            moved+=("$path")
        fi
    done
    # Leave unrelated files and correct links alone.
    for src in "${files[@]}"; do
        path=${src#*/.config/}
        target=$cfg/$path
        if [[ -L $target && $target -ef $src ]]; then continue; fi
        if [[ -e $target || -L $target ]]; then
            log BACKUP "$path"
            mkdir -p "$run/backup/${path%/*}"
            mv -- "$target" "$run/backup/$path"
            moved+=("$path")
        fi
    done
    if ! stow_apps; then
        restore_links
        fail "Stow failed. Check $run/backup for previous files."
    fi
    trap 'log ERROR "Command failed at line $LINENO (status $?)" >&2' ERR
    for src in "${files[@]}"; do
        target=$cfg/${src#*/.config/}
        [[ -L $target && $target -ef $src ]] || fail "Missing link at $target"
    done
    log OK "Verified ${#files[@]} Stow links"
    if [[ -x "$PWD/mango/.config/mango/scripts/theme.sh" ]]; then
        XDG_CONFIG_HOME="$cfg" "$PWD/mango/.config/mango/scripts/theme.sh" init
    fi
}

install_desktop() {
    start_run
    log INFO "Updating Arch and installing desktop packages"
    sudo pacman -Syu --needed "${packages[@]}"
    configure_desktop
}

validate_waybar() {
    local script
    for script in mango/.config/mango/*.sh mango/.config/mango/scripts/*.sh \
        fuzzel/.config/fuzzel/menus/*.sh waybar/.config/waybar/modules/*.sh; do
        bash -n "$script"
    done
    mango -c "$PWD/mango/.config/mango/config.conf" -p
    fuzzel --check-config --config="$PWD/fuzzel/.config/fuzzel/fuzzel.ini"
    fuzzel --check-config --config="$PWD/fuzzel/.config/fuzzel/menus/fuzzel.ini"
    if command -v python >/dev/null; then
        python - waybar/.config/waybar/config.jsonc waybar/.config/waybar/default-layout.jsonc <<'PY'
import json
import re
import sys
from pathlib import Path

tokens = r'"(?:\\.|[^"\\])*"|//[^\r\n]*|/\*[\s\S]*?\*/'
for path in sys.argv[1:]:
    config = Path(path).read_text()
    json.loads(re.sub(tokens, lambda token: token[0] if token[0].startswith('"') else " ", config))
PY
    else
        log WARN "Skipping Waybar JSONC check because Python is unavailable"
    fi
}

validate() {
    pacman -Qq "${packages[@]}" >/dev/null || fail "Missing packages. Run ./setup.sh install"
    log INFO "Checking configuration before deployment"
    local style
    for style in Regular Medium; do
        fc-scan --format '%{family[0]}:%{style[0]}' "fonts/MapleMono-NF-$style.ttf" |
            grep -Fxq "Maple Mono NF:$style" || fail "Missing or invalid Maple Mono NF $style"
    done
    bash -n setup.sh
    if [[ -x "$PWD/mango/.config/mango/scripts/theme.sh" ]]; then
        "$PWD/mango/.config/mango/scripts/theme.sh" init
    fi
    foot --check-config --config="$PWD/foot/.config/foot/foot.ini"
    validate_waybar
    [[ -f /usr/share/wayland-sessions/mango.desktop ]] || fail "Missing Mango session"
    [[ -x /usr/lib/mate-polkit/polkit-mate-authentication-agent-1 ]] || fail "Missing polkit agent"
    log OK "Configuration checks passed"
}

configure_desktop() {
    validate
    deploy
    if [[ $(xdg-mime query default inode/directory) != org.gnome.Nautilus.desktop ]]; then
        backup mimeapps.list
        xdg-mime default org.gnome.Nautilus.desktop inode/directory
    fi
    gsettings get org.gnome.desktop.interface color-scheme > "$run/previous-color-scheme"
    gsettings set org.gnome.desktop.interface color-scheme prefer-dark
    log OK "Desktop configured. Reload Mango or select it in SDDM."
}

remove_qtile() {
    start_run
    [[ -n ${WAYLAND_DISPLAY:-} ]] && pgrep -u "$UID" -x mango >/dev/null ||
        fail "Test Mango first and run this from a Mango terminal."
    if pgrep -x qtile >/dev/null; then fail "Qtile is still running."; fi
    [[ -f /usr/share/wayland-sessions/mango.desktop ]] || fail "Missing Mango session"
    if pacman -Qq qtile >/dev/null 2>&1; then
        log INFO "Removing only the Qtile package"
        sudo pacman -R qtile
    fi
    if [[ -e $cfg/qtile || -L $cfg/qtile ]]; then
        mkdir -p "$run/backup"
        log BACKUP "Moving Qtile config to $run/backup/qtile"
        mv -- "$cfg/qtile" "$run/backup/qtile"
    fi
    log OK "Qtile retired. SDDM and shared dependencies retained."
}

case ${1:-plan} in
    plan)
        log INFO "Read-only preview for $cfg"
        pacman -Si "${packages[@]}" >/dev/null
        for pkg in "${packages[@]}"; do
            if ! pacman -Qq "$pkg" >/dev/null 2>&1; then log ADD "$pkg"; fi
        done
        for src in "${files[@]}"; do log CONFIG "${src#*/.config/}"; done
        log INFO "Install runs a full Arch upgrade and sets Nautilus as file manager."
        log INFO "Qtile removal is separate. SDDM stays enabled."
        ;;
    validate) validate ;;
    link)
        case ${2:-} in
            '') start_run; validate; deploy ;;
            waybar) start_run; validate_waybar; deploy ;;
            *) fail "Usage: ./setup.sh link [waybar]" ;;
        esac
        ;;
    configure) start_run; configure_desktop ;;
    install) install_desktop ;;
    remove-qtile) remove_qtile ;;
    *) fail "Usage: ./setup.sh [plan|validate|link|install|configure|remove-qtile]" ;;
esac
