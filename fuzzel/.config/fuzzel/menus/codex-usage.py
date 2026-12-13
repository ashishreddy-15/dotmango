"""Print the active account's Codex quota windows for the Settings menu."""

import json
import subprocess
from datetime import datetime


def request(server, request_id, method, params):
    message = {"id": request_id, "method": method, "params": params}
    print(json.dumps(message), file=server.stdin, flush=True)
    for line in server.stdout:
        reply = json.loads(line)
        if reply.get("id") == request_id:
            return reply["result"]
    raise RuntimeError("Codex disconnected")


def read_limits():
    with subprocess.Popen(
        ["codex", "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
    ) as server:
        try:
            request(server, 1, "initialize", {
                "clientInfo": {"name": "dotmango", "version": "1"}
            })
            print('{"method":"initialized"}', file=server.stdin, flush=True)
            return request(server, 2, "account/rateLimits/read", {})
        finally:
            server.kill()


def window_label(minutes, fallback):
    if not minutes:
        return fallback
    if minutes % 1440 == 0:
        return f"{minutes // 1440}d"
    if minutes % 60 == 0:
        return f"{minutes // 60}h"
    return f"{minutes}m"


if __name__ == "__main__":
    result = read_limits()
    limits = result.get("rateLimitsByLimitId") or {"Codex": result["rateLimits"]}
    rows = []
    for name, snapshot in limits.items():
        for key in ("primary", "secondary"):
            window = snapshot.get(key)
            if window:
                label = window_label(window.get("windowDurationMins"), key)
                row = f"{snapshot.get('limitName') or name} · {label} · {window['usedPercent']}% used"
                if window.get("resetsAt"):
                    reset = datetime.fromtimestamp(window["resetsAt"]).astimezone()
                    row += f" · resets {reset:%a, %b %-d at %-I:%M %p %Z}"
                rows.append(row)
    print("\n".join(rows) or "No quota windows reported for this account")
