#!/usr/bin/env bash
# The notification bell (mako): a bell with how many notifications are active or waiting in mako's
# history (dim when none), or a crossed bell while Do Not Disturb is on.
#   notifications.sh           status, as waybar JSON (with tooltip previews)
#   notifications.sh restore   bring back the latest notification (same as Super+N)
#   notifications.sh dnd       toggle Do Not Disturb (mako mode "do-not-disturb")
#   notifications.sh clear     forget every active and waiting notification
set -u
refresh() { pkill -RTMIN+8 -x waybar 2>/dev/null || true; }

case "${1:-}" in
    restore) makoctl restore 2>/dev/null || true; refresh; exit 0 ;;
    dnd)     makoctl mode -t do-not-disturb >/dev/null 2>&1 || true; refresh; exit 0 ;;
    clear)
        for _ in $(seq 50); do
            makoctl history 2>/dev/null | grep -q '^Notification' || break
            makoctl restore >/dev/null 2>&1 || break
        done
        makoctl dismiss --all --no-history >/dev/null 2>&1 || true
        refresh; exit 0 ;;
esac

python3 - <<'PY'
import html
import json
import re
import subprocess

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

def truncate(text, limit=48):
    s = re.sub(r"\s+", " ", str(text or "")).strip()
    if len(s) > limit:
        return s[: limit - 1].rstrip() + "\u2026"
    return s

active = mako_json("list")
history = mako_json("history")
items = active + history
count = len(items)

dnd = False
try:
    modes = subprocess.check_output(["makoctl", "mode"], stderr=subprocess.DEVNULL, text=True).splitlines()
    dnd = "do-not-disturb" in [m.strip() for m in modes]
except Exception:
    pass

if dnd:
    text = "\uf1f6"
    cls = "dnd"
    header = "Do Not Disturb is on"
    if count > 0:
        header += f" \u00b7 {count} waiting"
else:
    text = "\uf0f3"
    cls = "waiting" if count > 0 else "empty"
    if count == 0:
        header = "No notifications"
    elif count == 1:
        header = "1 notification"
    else:
        header = f"{count} notifications"

# Maple Mono's bells extend past one character cell. Reserve the next cell even without a count.
text += "\u00a0"
if count > 0:
    text += str(count)

lines = [html.escape(header)]
if items:
    lines.append("")
    for it in items[:5]:
        app = str(field(it, "app_name", "") or field(it, "app-name", "") or "").strip()
        summary = str(field(it, "summary", "") or "").strip()
        parts = [p for p in (app, summary) if p]
        label = ": ".join(parts) if parts else "Notification"
        lines.append(f"\u2022 {html.escape(truncate(label))}")
    if count > 5:
        lines.append(f"\u2026 and {count - 5} more")

lines.append("")
lines.append("click: open \u00b7 right: Do Not Disturb \u00b7 middle: clear")

print(json.dumps({"text": text, "tooltip": "\n".join(lines), "class": cls}, ensure_ascii=False))
PY
