#!/usr/bin/env bash
# Single place that runs swayidle with the session's idle/lock configuration.
exec swayidle -w \
    timeout 300 'swaylock -f -c 111111' \
    timeout 600 'wlopm --off "*"' resume 'wlopm --on "*"' \
    before-sleep 'swaylock -f -c 111111'
