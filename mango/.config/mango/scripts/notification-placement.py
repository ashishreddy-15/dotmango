#!/usr/bin/env python3
import json
import subprocess


def set_external_mode(enabled):
    action = "-a" if enabled else "-r"
    return subprocess.run(
        ["makoctl", "mode", action, "external-monitor"],
        stdout=subprocess.DEVNULL,
        check=False,
    ).returncode == 0


def main():
    applied = None
    with subprocess.Popen(
        ["mmsg", "watch", "all-monitors"], stdout=subprocess.PIPE, text=True
    ) as monitor_watch:
        for line in monitor_watch.stdout:
            update = json.loads(line)
            monitors = update["monitors"] if isinstance(update, dict) else update
            external_focused = any(
                monitor["name"] == "HDMI-A-1" and monitor["active"]
                for monitor in monitors
            )
            if external_focused != applied and set_external_mode(external_focused):
                applied = external_focused

    if applied:
        set_external_mode(False)


if __name__ == "__main__":
    main()
