#!/usr/bin/env python3
"""Invoke org.kde.StatusNotifierItem.ContextMenu(x, y) for tray items without DBusMenu.

Wine/Proton apps (e.g. Battle.net) expose StatusNotifierItem without a com.canonical.dbusmenu
object and expect right-click to call ContextMenu(x, y) directly on D-Bus.

When running under Hyprland, prints a JSON line describing the newly opened floating popup
window (address, class, x, y, w, h) so Quickshell can place a click-outside backdrop around it.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time

WATCHER_BUS = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
WATCHER_IFACE = "org.kde.StatusNotifierWatcher"
ITEM_IFACE = "org.kde.StatusNotifierItem"


def busctl_json(args: list[str]) -> dict | None:
    try:
        proc = subprocess.run(
            ["busctl", "--user", "--json=short", *args],
            capture_output=True,
            text=True,
            timeout=2.0,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0 or not proc.stdout.strip():
        return None
    try:
        return json.loads(proc.stdout)
    except json.JSONDecodeError:
        return None


def get_registered_items() -> list[tuple[str, str]]:
    data = busctl_json(
        ["get-property", WATCHER_BUS, WATCHER_PATH, WATCHER_IFACE, "RegisteredStatusNotifierItems"]
    )
    if not data or not isinstance(data.get("data"), list):
        return []
    result: list[tuple[str, str]] = []
    for entry in data["data"]:
        if not isinstance(entry, str):
            continue
        slash = entry.find("/")
        if slash <= 0:
            result.append((entry, "/StatusNotifierItem"))
        else:
            result.append((entry[:slash], entry[slash:]))
    return result


def get_item_property(service: str, path: str, prop: str) -> str:
    data = busctl_json(["get-property", service, path, ITEM_IFACE, prop])
    if data and isinstance(data.get("data"), str):
        return data["data"]
    return ""


def find_item(target_id: str, target_title: str) -> tuple[str, str, str] | None:
    items = get_registered_items()
    fallback: tuple[str, str, str] | None = None
    for service, path in items:
        item_id = get_item_property(service, path, "Id")
        if target_id and item_id == target_id:
            return (service, path, item_id)
        if fallback is None and target_title:
            item_title = get_item_property(service, path, "Title")
            if item_title == target_title:
                fallback = (service, path, item_id)
    return fallback


def xrandr_output_offset(screen_name: str) -> tuple[int, int] | None:
    if not screen_name:
        return None
    try:
        proc = subprocess.run(
            ["xrandr", "--query"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0:
        return None
    pattern = re.compile(
        rf"^{re.escape(screen_name)}\s+connected\b.*?\b\d+x\d+([+-]\d+)([+-]\d+)\b"
    )
    for line in proc.stdout.splitlines():
        match = pattern.match(line)
        if match:
            return (int(match.group(1)), int(match.group(2)))
    return None


def hypr_clients() -> list[dict]:
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return []
    try:
        proc = subprocess.run(
            ["hyprctl", "clients", "-j"],
            capture_output=True,
            text=True,
            timeout=1.0,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return []
    if proc.returncode != 0 or not proc.stdout.strip():
        return []
    try:
        data = json.loads(proc.stdout)
    except json.JSONDecodeError:
        return []
    return data if isinstance(data, list) else []


def wait_for_popup(existing_addrs: set[str], timeout_s: float = 1.5) -> dict | None:
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return None
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        for client in hypr_clients():
            addr = client.get("address")
            if not addr or addr in existing_addrs:
                continue
            if not client.get("mapped", True) or not client.get("floating", False):
                continue
            at = client.get("at")
            size = client.get("size")
            if (
                isinstance(at, list)
                and len(at) == 2
                and isinstance(size, list)
                and len(size) == 2
                and size[0] > 0
                and size[1] > 0
            ):
                return {
                    "address": str(addr),
                    "class": str(client.get("class") or ""),
                    "x": int(at[0]),
                    "y": int(at[1]),
                    "w": int(size[0]),
                    "h": int(size[1]),
                }
        time.sleep(0.03)
    return None


def main() -> int:
    if len(sys.argv) < 8:
        return 2

    target_id = sys.argv[1]
    target_title = sys.argv[2]
    screen_name = sys.argv[3]
    try:
        local_x = int(float(sys.argv[4]))
        local_y = int(float(sys.argv[5]))
        global_x = int(float(sys.argv[6]))
        global_y = int(float(sys.argv[7]))
    except ValueError:
        return 2

    found = find_item(target_id, target_title)
    if found is None:
        return 1

    service, path, item_id = found
    if item_id.startswith("wine-"):
        offset = xrandr_output_offset(screen_name)
        if offset is not None:
            x, y = offset[0] + local_x, offset[1] + local_y
        else:
            x, y = local_x, local_y
    else:
        x, y = global_x, global_y

    existing_addrs = {str(c["address"]) for c in hypr_clients() if c.get("address")}

    proc = subprocess.run(
        ["busctl", "--user", "call", service, path, ITEM_IFACE, "ContextMenu", "ii", str(x), str(y)],
        capture_output=True,
        text=True,
        timeout=2.0,
        check=False,
    )
    if proc.returncode != 0:
        return proc.returncode

    popup = wait_for_popup(existing_addrs)
    if popup is not None:
        print(json.dumps(popup), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
