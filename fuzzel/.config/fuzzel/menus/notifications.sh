#!/usr/bin/env bash
# Notification center (fuzzel + mako): browse active & waiting notifications,
# toggle Do Not Disturb, restore the latest toast, or clear history.
set -u

. "$(dirname "$0")/lib.sh"

WAYBAR_NOTIF="${XDG_CONFIG_HOME:-$HOME/.config}/waybar/modules/notifications.sh"

if menu_running; then
    pkill -x fuzzel
    exit 0
fi

refresh_bar() {
    pkill -RTMIN+8 -x waybar 2>/dev/null || true
}

parse_notifications() {
    python3 - "$@" <<'PY'
import html
import json
import re
import subprocess
import sys

def mako_json(cmd):
    try:
        out = subprocess.check_output(["makoctl", cmd, "-j"], stderr=subprocess.DEVNULL, text=True)
        parsed = json.loads(out)
    except Exception:
        return []
    if isinstance(parsed, list):
        return parsed
    if isinstance(parsed, dict):
        data = parsed.get("data", [])
        if data and isinstance(data[0], list):
            return data[0]
        return data if isinstance(data, list) else []
    return []

def field(item, key, default=""):
    val = item.get(key, default)
    if isinstance(val, dict):
        return val.get("data", default)
    return default if val is None else val

def one_line(text, limit=38):
    s = re.sub(r"\s+", " ", html.unescape(str(text or ""))).strip()
    if len(s) > limit:
        return s[: limit - 1].rstrip() + "\u2026"
    return s

mode = sys.argv[1] if len(sys.argv) > 1 else "rows"

active = mako_json("list")
history = mako_json("history")

if mode == "detail":
    source = sys.argv[2]
    idx = int(sys.argv[3])
    items = active if source == "active" else history
    if not (0 <= idx < len(items)):
        sys.exit(1)
    it = items[idx]
    nid = field(it, "id", "")
    app = html.unescape(str(field(it, "app_name", "") or field(it, "app-name", "") or "Notification")).strip()
    summary = html.unescape(str(field(it, "summary", ""))).strip()
    raw_body = html.unescape(str(field(it, "body", ""))).strip()
    actions = field(it, "actions", {})
    has_default = "default" in actions if isinstance(actions, dict) else False
    header = f"{app}: {summary}" if summary else app
    preview_header = one_line(header, 84)
    preview_body = one_line(raw_body, 220)
    print(json.dumps({
        "id": nid,
        "source": source,
        "index": idx,
        "header": preview_header,
        "body": preview_body,
        "copy_text": f"{header}\n{raw_body}".strip() if raw_body else header,
        "has_default": has_default,
    }))
    sys.exit(0)

dnd = False
try:
    modes = subprocess.check_output(["makoctl", "mode"], stderr=subprocess.DEVNULL, text=True).splitlines()
    dnd = "do-not-disturb" in [m.strip() for m in modes]
except Exception:
    pass

def row(glyph, label, value=""):
    left = f"{glyph}  {label}"
    if not value:
        return left
    pad = max(2, 49 - len(left) - len(value))
    return f"{left}{' ' * pad}{value}"

print(f"{row('\uf1f6', 'Do Not Disturb', 'on' if dnd else 'off')}\tdnd")
if history:
    print(f"{row('\uf0e2', 'Restore latest', str(len(history)))}\trestore")
if active or history:
    print(f"{row('\uf1f8', 'Clear all', str(len(active) + len(history)))}\tclear")

for source, items, icon in (("active", active, "\uf0f3"), ("history", history, "\uf1da")):
    for idx, it in enumerate(items):
        nid = field(it, "id", "")
        app = str(field(it, "app_name", "") or field(it, "app-name", "") or "").strip()
        summary = str(field(it, "summary", "") or "").strip()
        body = str(field(it, "body", "") or "").strip()
        urgency = str(field(it, "urgency", "") or "").strip().lower()
        glyph = "\uf071" if urgency == "critical" else icon
        parts = [p for p in (app, summary) if p]
        title = ": ".join(parts) if parts else "Notification"
        if body and len(title) < 28:
            title = f"{title} \u2014 {body}"
        print(f"{glyph}  {one_line(title)}\titem:{source}:{idx}:{nid}")
PY
}

show_detail() {
    local spec=$1
    local rest=${spec#item:}
    local source=${rest%%:*}
    rest=${rest#*:}
    local idx=${rest%%:*}

    local info
    info=$(parse_notifications detail "$source" "$idx") || return 0

    local header body copy_text nid has_default
    readarray -t parsed < <(python3 -c '
import json, sys
d = json.loads(sys.stdin.read())
print(d["id"])
print(d["has_default"])
print(d["header"])
print(d["body"].replace("\n", " "))
' <<< "$info")
    nid=${parsed[0]:-}
    has_default=${parsed[1]:-False}
    header=${parsed[2]:-Notification}
    body=${parsed[3]:-}
    copy_text=$(python3 -c 'import json,sys; print(json.loads(sys.stdin.read())["copy_text"])' <<< "$info")

    local mesg="$header"
    [[ -n "$body" ]] && mesg="$header"$'\n'"$body"

    local -a actions=()
    if [[ "$source" == "active" && -n "$nid" ]]; then
        [[ "$has_default" == "True" ]] && actions+=("$(row $'\uf064' "Open / invoke")"$'\t'"invoke")
        actions+=("$(row $'\uf00d' "Dismiss")"$'\t'"dismiss")
    elif [[ "$source" == "history" ]]; then
        actions+=("$(row $'\uf0e2' "Restore latest")"$'\t'"restore")
    fi
    actions+=("$(row $'\uf0ea' "Copy text")"$'\t'"copy")
    actions+=("$(row $'\uf060' "Back")"$'\t'"back")

    local pick
    pick=$(printf '%s\n' "${actions[@]}" | menu "Notification" \
        --mesg="$mesg" \
        --with-nth=1 --match-nth=1 --accept-nth=2 \
        --only-match --lines="${#actions[@]}") || return 0

    case "$pick" in
        invoke)
            makoctl invoke -n "$nid" default 2>/dev/null || true
            refresh_bar
            exit 0
            ;;
        dismiss)
            makoctl dismiss -n "$nid" 2>/dev/null || true
            refresh_bar
            ;;
        restore)
            makoctl restore 2>/dev/null || true
            refresh_bar
            exit 0
            ;;
        copy)
            printf '%s' "$copy_text" | wl-copy
            exit 0
            ;;
        back)
            return 0
            ;;
    esac
}

while true; do
    rows=$(parse_notifications rows)
    line_count=$(printf '%s\n' "$rows" | grep -c .)
    (( line_count > 10 )) && line_count=10

    extra_args=()
    if ! printf '%s\n' "$rows" | grep -q $'\titem:'; then
        extra_args+=(--mesg="No notifications")
    fi

    choice=$(printf '%s\n' "$rows" | menu "Notifications" \
        --with-nth=1 --match-nth=1 --accept-nth=2 \
        --only-match --lines="$line_count" "${extra_args[@]}") || exit 0

    case "$choice" in
        dnd)
            makoctl mode -t do-not-disturb >/dev/null 2>&1 || true
            refresh_bar
            ;;
        restore)
            makoctl restore 2>/dev/null || true
            refresh_bar
            exit 0
            ;;
        clear)
            "$WAYBAR_NOTIF" clear
            ;;
        item:*)
            show_detail "$choice"
            ;;
    esac
done
