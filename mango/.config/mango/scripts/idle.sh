#!/usr/bin/env bash
# Single place that runs swayidle with the session's idle/lock configuration.
LOCK_CMD="\"${XDG_CONFIG_HOME:-$HOME/.config}/mango/scripts/lock.sh\" -f"
exec swayidle -w \
    timeout 300 "$LOCK_CMD" \
    timeout 600 'wlopm --off "*"' resume 'wlopm --on "*"' \
    before-sleep "$LOCK_CMD"
