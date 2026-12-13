#!/usr/bin/env bash
# "● rec 1:23" while the screen is being recorded; prints nothing otherwise (waybar then hides the module).
# Understands the dotfiles' screenrecord script (its state dir) and plain wf-recorder.
#   recording.sh        status, as waybar JSON
#   recording.sh stop   stop the recording
set -u
state="${XDG_RUNTIME_DIR:-/tmp}/screenrecord"

if [ "${1:-}" = stop ]; then
    if command -v screenrecord >/dev/null; then exec screenrecord stop; fi
    pkill -INT -x wf-recorder
    exit 0
fi

since=""
if [ -f "$state/pid" ] && kill -0 "$(cat "$state/pid")" 2>/dev/null; then
    since=$(cat "$state/since" 2>/dev/null)
elif pid=$(pgrep -o -x wf-recorder); then
    since=$(stat -c %Y "/proc/$pid" 2>/dev/null)
fi

if [ -z "$since" ]; then echo '{"text": ""}'; exit 0; fi

secs=$(( $(date +%s) - ${since%.*} ))
(( secs < 0 )) && secs=0
printf '{"text": "<span size=\\"8pt\\">\uf111</span> rec %d:%02d", "tooltip": "Recording (click: stop)", "class": "recording"}\n' \
    $(( secs / 60 )) $(( secs % 60 ))
