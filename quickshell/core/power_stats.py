#!/usr/bin/env python3
"""Collect live battery, USB-C PD charger wattage, and top power-drawing apps."""

from __future__ import annotations

import json
import os
import time
from pathlib import Path

POWER_SUPPLY_DIR = Path("/sys/class/power_supply")
CLK_TCK = os.sysconf(os.sysconf_names["SC_CLK_TCK"])

APP_ALIASES: dict[str, str] = {
    "zen-bin": "Zen Browser",
    "zen": "Zen Browser",
    "firefox": "Firefox",
    "firefox-bin": "Firefox",
    "teams-for-linux": "Microsoft Teams",
    "slack": "Slack",
    "chrome": "Google Chrome",
    "chromium": "Chromium",
    "msedge": "Microsoft Edge",
    "ghostty": "Ghostty",
    "opencode": "OpenCode",
    "quickshell": "Quickshell",
    "qs": "Quickshell",
    "hyprland": "Hyprland",
    "code": "VS Code",
    "zed-editor": "Zed",
    "spotify": "Spotify",
    "discord": "Discord",
    "vesktop": "Vesktop",
    "obsidian": "Obsidian",
    "nvim": "Neovim",
    "btop": "btop",
    "pipewire": "PipeWire",
    "wireplumber": "WirePlumber",
}

BROWSER_HELPER_NAMES = {
    "Web Content",
    "Isolated Web Co",
    "Isolated Servic",
    "Privileged Cont",
    "RDD Process",
    "Socket Process",
    "Utility Process",
    "WebExtensions",
    "File Content",
    "GeckoMain",
}


def read_int(path: Path) -> int | None:
    try:
        return int(path.read_text(encoding="utf-8").strip())
    except (OSError, ValueError):
        return None


def read_str(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8").strip()
    except OSError:
        return ""


def collect_power_supply() -> dict[str, object]:
    bat_status = "Unknown"
    bat_power_w = 0.0
    energy_now_wh = 0.0
    energy_full_wh = 0.0
    health_pct = 0
    cycles = 0

    ac_online = False
    charger_max_w = 0.0
    charger_now_w = 0.0
    charger_v = 0.0
    charger_a = 0.0

    if not POWER_SUPPLY_DIR.is_dir():
        return {
            "status": bat_status,
            "bat_power_w": bat_power_w,
            "energy_now_wh": energy_now_wh,
            "energy_full_wh": energy_full_wh,
            "health_pct": health_pct,
            "cycles": cycles,
            "ac_online": ac_online,
            "charger_max_w": charger_max_w,
            "charger_now_w": charger_now_w,
            "charger_v": charger_v,
            "charger_a": charger_a,
        }

    for entry in sorted(POWER_SUPPLY_DIR.iterdir()):
        if not entry.is_dir():
            continue
        ps_type = read_str(entry / "type")
        if ps_type == "Battery":
            bat_status = read_str(entry / "status") or bat_status
            power_now = read_int(entry / "power_now")
            if power_now is not None:
                bat_power_w = abs(power_now) / 1_000_000.0
            else:
                cur = read_int(entry / "current_now")
                volt = read_int(entry / "voltage_now")
                if cur is not None and volt is not None:
                    bat_power_w = abs(cur * volt) / 1_000_000_000_000.0

            e_now = read_int(entry / "energy_now")
            e_full = read_int(entry / "energy_full")
            e_design = read_int(entry / "energy_full_design")
            if e_now is not None:
                energy_now_wh = e_now / 1_000_000.0
            if e_full is not None:
                energy_full_wh = e_full / 1_000_000.0
            if e_full and e_design and e_design > 0:
                health_pct = min(100, round((e_full / e_design) * 100))

            cyc = read_int(entry / "cycle_count")
            if cyc is not None and cyc > 0:
                cycles = cyc
        else:
            online = read_int(entry / "online") == 1
            if online:
                ac_online = True
            v_max = read_int(entry / "voltage_max") or 0
            c_max = read_int(entry / "current_max") or 0
            v_now = read_int(entry / "voltage_now") or 0
            c_now = read_int(entry / "current_now") or 0
            if online or (v_max > 0 and c_max > 0):
                w_max = (v_max * c_max) / 1_000_000_000_000.0
                if w_max > charger_max_w:
                    charger_max_w = w_max
                    charger_v = v_max / 1_000_000.0
                    charger_a = c_max / 1_000_000.0
                w_now = (v_now * c_now) / 1_000_000_000_000.0
                if w_now > charger_now_w:
                    charger_now_w = w_now

    return {
        "status": bat_status,
        "bat_power_w": round(bat_power_w, 2),
        "energy_now_wh": round(energy_now_wh, 1),
        "energy_full_wh": round(energy_full_wh, 1),
        "health_pct": health_pct,
        "cycles": cycles,
        "ac_online": ac_online,
        "charger_max_w": round(charger_max_w, 1),
        "charger_now_w": round(charger_now_w, 1),
        "charger_v": round(charger_v, 1),
        "charger_a": round(charger_a, 2),
    }


def classify_app(comm: str, cmdline: str, parent_comm: str) -> str:
    if "o365-profiles/" in cmdline:
        after = cmdline.split("o365-profiles/", 1)[1]
        profile = after.split("\x00", 1)[0].split("/", 1)[0].split(" ", 1)[0]
        if profile:
            if profile.lower() == "teams":
                return "Microsoft Teams"
            return f"Microsoft {profile}"

    if comm in BROWSER_HELPER_NAMES:
        lower_cmd = cmdline.lower()
        if "zen" in lower_cmd or "zen" in parent_comm.lower():
            return "Zen Browser"
        if "firefox" in lower_cmd or "firefox" in parent_comm.lower():
            return "Firefox"

    parts = [p for p in cmdline.split("\x00") if p]
    exe_base = os.path.basename(parts[0]) if parts else comm
    exe_lower = exe_base.lower()
    comm_lower = comm.lower()

    if exe_lower in APP_ALIASES:
        return APP_ALIASES[exe_lower]
    if comm_lower in APP_ALIASES:
        return APP_ALIASES[comm_lower]

    if "teams-for-linux" in cmdline:
        return "Microsoft Teams"
    if "/slack" in cmdline.lower():
        return "Slack"
    if "/opencode" in cmdline.lower() or "opencode" == exe_lower:
        return "OpenCode"

    # For interpreters, inspect the script name if available
    if exe_lower in {"python", "python3", "node", "bun"} and len(parts) > 1:
        for arg in parts[1:]:
            if not arg.startswith("-"):
                script = os.path.basename(arg)
                if script and script not in {"-c", "-m"}:
                    if "opencode" in script.lower():
                        return "OpenCode"
                    return script

    return comm or exe_base or "Unknown"


def sample_processes() -> tuple[float, dict[int, tuple[int, str]]]:
    my_pid = os.getpid()
    now = time.monotonic()
    raw: dict[int, tuple[int, int, str, str]] = {}

    for entry in os.scandir("/proc"):
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        if pid == my_pid:
            continue
        try:
            with open(f"{entry.path}/cmdline", encoding="utf-8", errors="ignore") as f:
                cmdline = f.read()
            if not cmdline:
                # Skip kernel threads without reading /stat
                continue
            with open(f"{entry.path}/stat", encoding="utf-8", errors="ignore") as f:
                stat_text = f.read()
            rparen = stat_text.rfind(")")
            lparen = stat_text.find("(")
            if lparen < 0 or rparen < 0:
                continue
            comm = stat_text[lparen + 1 : rparen]
            fields = stat_text[rparen + 2 :].split()
            if len(fields) < 13:
                continue
            ppid = int(fields[1])
            ticks = int(fields[11]) + int(fields[12])
            raw[pid] = (ticks, ppid, comm, cmdline)
        except (OSError, ValueError):
            continue

    result: dict[int, tuple[int, str]] = {}
    for pid, (ticks, ppid, comm, cmdline) in raw.items():
        parent_comm = raw[ppid][2] if ppid in raw else ""
        app = classify_app(comm, cmdline, parent_comm)
        result[pid] = (ticks, app)

    return now, result


def sample_cache_path() -> Path:
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir and Path(runtime_dir).is_dir():
        return Path(runtime_dir) / "qs-power-sample.json"
    return Path("/tmp/opencode") / f"qs-power-sample-{os.getuid()}.json"


def load_previous_sample(path: Path, now: float) -> tuple[float, dict[int, int]] | None:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        prev_time = float(data["t"])
        dt = now - prev_time
        if 0.35 <= dt <= 300.0:
            prev_procs = {int(k): int(v) for k, v in data["p"].items()}
            return prev_time, prev_procs
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return None


def save_sample(path: Path, now: float, procs: dict[int, tuple[int, str]]) -> None:
    payload = json.dumps({"t": now, "p": {str(pid): ticks for pid, (ticks, _) in procs.items()}})
    tmp = path.with_suffix(".tmp")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(payload)
        os.replace(tmp, path)
    except OSError:
        pass


def collect_top_apps(bat_power_w: float, is_discharging: bool) -> tuple[list[dict[str, object]], float]:
    cache = sample_cache_path()
    now, curr = sample_processes()
    prev = load_previous_sample(cache, now)

    if prev is None:
        # First open: take a quick live delta so numbers appear immediately
        prev_time = now
        prev_ticks = {pid: ticks for pid, (ticks, _) in curr.items()}
        time.sleep(0.35)
        now, curr = sample_processes()
    else:
        prev_time, prev_ticks = prev

    save_sample(cache, now, curr)

    dt = max(now - prev_time, 0.05)
    app_cpu: dict[str, float] = {}
    total_cpu = 0.0

    for pid, (ticks, app) in curr.items():
        old = prev_ticks.get(pid)
        if old is None or ticks < old:
            continue
        delta_ticks = ticks - old
        if delta_ticks <= 0:
            continue
        cpu_pct = (delta_ticks / CLK_TCK) / dt * 100.0
        app_cpu[app] = app_cpu.get(app, 0.0) + cpu_pct
        total_cpu += cpu_pct

    # Estimate dynamic compute share of battery draw when discharging
    active_power_w = 0.0
    if is_discharging and bat_power_w > 0.0 and total_cpu > 0.0:
        active_power_w = bat_power_w * (total_cpu / (total_cpu + 15.0))

    ranked = sorted(app_cpu.items(), key=lambda kv: kv[1], reverse=True)[:5]
    max_cpu = ranked[0][1] if ranked else 1.0

    apps: list[dict[str, object]] = []
    for name, cpu in ranked:
        if cpu < 0.05:
            continue
        est_w = (active_power_w * (cpu / total_cpu)) if (active_power_w > 0.0 and total_cpu > 0.0) else 0.0
        apps.append(
            {
                "name": name,
                "cpu": round(cpu, 1),
                "watts": round(est_w, 2),
                "bar": round(min(1.0, cpu / max(max_cpu, 1.0)), 3),
            }
        )

    return apps, round(total_cpu, 1)


def main() -> None:
    supply = collect_power_supply()
    is_discharging = supply["status"] == "Discharging"
    apps, total_cpu = collect_top_apps(float(supply["bat_power_w"]), is_discharging)
    supply["apps"] = apps
    supply["total_cpu"] = total_cpu
    print(json.dumps(supply))


if __name__ == "__main__":
    main()
