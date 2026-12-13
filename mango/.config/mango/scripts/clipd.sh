#!/usr/bin/env bash
# Clipboard history watcher for waybar/fuzzel.
# Started once per session; stores text and PNG entries in ~/.local/share/waybar-clipboard/.
set -u

DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/waybar-clipboard"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/waybar-clipd.lock"
PID_FILE="${XDG_RUNTIME_DIR:-/tmp}/waybar-clipd.pid"
MAX_BYTES=$((5 * 1024 * 1024))
MAX_ENTRIES=100

store_entry() {
    local expected_type=${1:-auto}

    # wl-paste --watch sets CLIPBOARD_STATE=sensitive when x-kde-passwordManagerHint is present,
    # and nil/clear when the clipboard is empty.
    case "${CLIPBOARD_STATE:-data}" in
        sensitive|nil|clear) return 0 ;;
    esac

    # Double-check offered MIME types for password-manager hints.
    local types
    if types=$(wl-paste --list-types 2>/dev/null); then
        if printf '%s\n' "$types" | grep -qx 'x-kde-passwordManagerHint'; then
            return 0
        fi
    fi

    mkdir -p "$DATA_DIR"

    python3 -c '
import hashlib
import os
import sys
import time

data_dir, max_bytes_s, max_entries_s, expected_type = sys.argv[1:5]
max_bytes = int(max_bytes_s)
max_entries = int(max_entries_s)

data = sys.stdin.buffer.read(max_bytes + 1)
if not data or len(data) > max_bytes:
    sys.exit(0)

is_png = data.startswith(b"\x89PNG\r\n\x1a\n")
if expected_type == "image/png" and not is_png:
    sys.exit(0)

if is_png:
    ext = "png"
else:
    ext = "txt"
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        sys.exit(0)
    if not text.strip():
        sys.exit(0)

digest = hashlib.sha256(data).hexdigest()[:16]
ts = time.time_ns()
target = os.path.join(data_dir, f"{ts:019d}-{digest}.{ext}")
tmp = os.path.join(data_dir, f".tmp-{os.getpid()}-{ts}.{ext}")

with open(tmp, "wb") as f:
    f.write(data)
os.replace(tmp, target)

# Deduplicate identical content (same hash and type) by removing older files.
suffix = f"-{digest}.{ext}"
for name in os.listdir(data_dir):
    if name.endswith(suffix) and os.path.join(data_dir, name) != target:
        try:
            os.unlink(os.path.join(data_dir, name))
        except OSError:
            pass

# Prune oldest entries beyond max_entries.
entries = sorted(
    (n for n in os.listdir(data_dir) if not n.startswith(".") and (n.endswith(".txt") or n.endswith(".png"))),
    reverse=True,
)
for old in entries[max_entries:]:
    try:
        os.unlink(os.path.join(data_dir, old))
    except OSError:
        pass
' "$DATA_DIR" "$MAX_BYTES" "$MAX_ENTRIES" "$expected_type"
}

if [[ "${1:-}" == "--store" ]]; then
    store_entry "${2:-auto}"
    exit 0
fi

mkdir -p "$DATA_DIR"
exec 9>>"$LOCK_FILE"
if ! flock -n 9; then
    echo "clipd: already running" >&2
    exit 1
fi
printf '%s\n' "$$" > "$PID_FILE"

pids=()
cleanup() {
    for p in "${pids[@]:-}"; do
        kill "$p" 2>/dev/null || true
    done
    rm -f "$PID_FILE"
}
trap cleanup EXIT INT TERM

SELF=$(readlink -f "$0")

wl-paste --type text --watch "$SELF" --store text &
pids+=("$!")

wl-paste --type image/png --watch "$SELF" --store image/png &
pids+=("$!")

wait -n "${pids[@]}" 2>/dev/null || wait "${pids[@]}" 2>/dev/null || true
