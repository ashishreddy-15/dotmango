#!/usr/bin/env bash
# Clipboard history picker (fuzzel).
# Enter copies the selected entry back to the clipboard and promotes it to the top.
# Ctrl+Delete deletes the selected entry.
set -u

. "$(dirname "$0")/lib.sh"

DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/waybar-clipboard"

if [[ -z "${MENU_CHOICE:-}" ]] && menu_running; then
    pkill -x fuzzel
    exit 0
fi

build_rows() {
    python3 - "$DATA_DIR" <<'PY'
import os
import re
import struct
import sys

data_dir = sys.argv[1]
if not os.path.isdir(data_dir):
    sys.exit(0)

entries = sorted(
    (n for n in os.listdir(data_dir) if not n.startswith(".") and (n.endswith(".txt") or n.endswith(".png"))),
    reverse=True,
)

for name in entries:
    path = os.path.join(data_dir, name)
    if name.endswith(".png"):
        dims = ""
        try:
            with open(path, "rb") as f:
                hdr = f.read(24)
            if len(hdr) >= 24 and hdr.startswith(b"\x89PNG\r\n\x1a\n"):
                w, h = struct.unpack(">II", hdr[16:24])
                dims = f"  {w}\u00d7{h}"
        except OSError:
            pass
        print(f"{name}\t\uf03e  Image{dims}")
    else:
        try:
            with open(path, "r", encoding="utf-8", errors="replace") as f:
                raw = f.read(4096)
        except OSError:
            continue
        one_line = raw.replace("\r\n", "\n").replace("\r", "\n")
        one_line = re.sub(r"\n+", " \u23ce ", one_line)
        one_line = re.sub(r"[ \t]+", " ", one_line).strip()
        if not one_line:
            continue
        if len(one_line) > 39:
            one_line = one_line[:38].rstrip() + "\u2026"
        print(f"{name}\t\uf0ea  {one_line}")
PY
}

promote_and_copy() {
    local name=$1
    local path="$DATA_DIR/$name"
    [[ -f "$path" ]] || return 1

    if [[ "$name" == *.png ]]; then
        wl-copy --type image/png < "$path"
    else
        wl-copy < "$path"
    fi

    # Move entry to the top with a fresh nanosecond timestamp.
    local rest=${name#*-}
    local new_name
    new_name=$(python3 -c 'import time; print(f"{time.time_ns():019d}")')-"$rest"
    if [[ "$new_name" != "$name" && -f "$path" ]]; then
        mv -f "$path" "$DATA_DIR/$new_name" 2>/dev/null || true
    fi
}

delete_entry() {
    local name=$1
    [[ -n "$name" && "$name" != "__empty__" ]] && rm -f "$DATA_DIR/$name"
}

if [[ -n "${MENU_CHOICE:-}" ]]; then
    if [[ "$MENU_CHOICE" == delete:* ]]; then
        delete_entry "${MENU_CHOICE#delete:}"
    else
        promote_and_copy "$MENU_CHOICE"
    fi
    exit 0
fi

while true; do
    rows=$(build_rows)
    if [[ -z "$rows" ]]; then
        menu "Clipboard" \
            --lines=1 \
            --with-nth=2 \
            --accept-nth=1 \
            <<< $'__empty__\tNothing copied yet' >/dev/null || true
        exit 0
    fi

    choice=$(menu "Clipboard" \
        --with-nth=2 \
        --accept-nth=1 \
        --match-nth=2 \
        --mesg="Enter: copy  ·  Ctrl+Del: delete" \
        --override=key-bindings.delete-next-word=Mod1+d \
        --override=key-bindings.custom-1=Control+Delete \
        <<< "$rows")
    rc=$?

    if (( rc == 0 )); then
        [[ -n "$choice" && "$choice" != "__empty__" ]] && promote_and_copy "$choice"
        exit 0
    elif (( rc == 10 )); then
        delete_entry "$choice"
        continue
    else
        exit 0
    fi
done
