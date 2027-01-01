import datetime
import json
import os
import shutil
import socket
import subprocess
import time
import urllib.error
import urllib.request
from pathlib import Path

WEB_ADDRESS = os.environ.get("HOMELAB_WEB_ADDRESS", "10.201.0.2")
STATUS_DIR = Path(os.environ.get("HOMELAB_HEALTH_DIR", "/run/homelab-health"))
STATUS_FILE = STATUS_DIR / "status.json"
SMART_CACHE = Path(os.environ.get("HOMELAB_HEALTH_STATE_DIR", "/var/lib/homelab-health")) / "smart.json"
NOTIFY_STATE = Path(
    os.environ.get("HOMELAB_NOTIFY_STATE", "/var/lib/homelab-notify/state.json")
)
NOTIFY_ENABLED = os.environ.get("HOMELAB_TELEGRAM_NOTIFY") == "1"
NOTIFY_BOOT_GRACE_SECONDS = float(os.environ.get("HOMELAB_NOTIFY_BOOT_GRACE_SECONDS", "420"))
UPTIME_FILE = Path(os.environ.get("HOMELAB_UPTIME_FILE", "/proc/uptime"))
BACKUP_MARKER = Path(os.environ.get("HOMELAB_BACKUP_MARKER", "/var/lib/homelab-backup/last-success"))
BACKUP_ENABLED = os.environ.get("HOMELAB_BACKUP_ENABLED") == "1"
BACKUP_WARN_HOURS = 26.0
BACKUP_ERROR_HOURS = 48.0
MEDIA_ROOT = os.environ.get("HOMELAB_MEDIA_ROOT", "/srv/homelab-media")
SMART_DEVICE = os.environ.get(
    "HOMELAB_SMART_DEVICE",
    "/dev/disk/by-id/ata-ST2000DM001-1CH164_Z1E66CLJ",
)
SMART_TTL = 6 * 3600
SMART_FAILURE_TTL = 600
DASHBOARD_URL = os.environ.get("HOMELAB_DASHBOARD_URL", "http://" + WEB_ADDRESS + ":3000")
UNITS = [
    "cloudflared-homelab-pi.service",
    "sshd.service",
    "jellyfin-ready.target",
    "radarr-ready.target",
    "sonarr-ready.target",
    "prowlarr-ready.target",
    "qbittorrent-ready.target",
    "seerr-ready.target",
    "recyclarr-ready.target",
    "bazarr.service",
    "flaresolverr.service",
]
ARR_HEALTH = [
    ("Radarr", "http://127.0.0.1:7878/api/v3/health", "HOMEPAGE_VAR_RADARR_API_KEY"),
    ("Sonarr", "http://127.0.0.1:8989/api/v3/health", "HOMEPAGE_VAR_SONARR_API_KEY"),
    ("Prowlarr", "http://127.0.0.1:9696/api/v1/health", "HOMEPAGE_VAR_PROWLLARR_API_KEY"),
]


def add_issue(issues, severity, check, message):
    issues.append({"severity": severity, "check": check, "message": message})


def run(args, timeout=10):
    try:
        return subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None


def http_get(url, headers=None, timeout=3):
    request = urllib.request.Request(url, headers=headers or {})
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            body = response.read(65536).decode("utf-8", "replace")
            return response.status, body
    except urllib.error.HTTPError as exc:
        return exc.code, ""
    except Exception:
        return None, ""


def disk_percent(path):
    usage = shutil.disk_usage(path)
    return round((usage.used / usage.total) * 100.0, 1)


def check_temperature(issues):
    try:
        raw = Path("/sys/class/thermal/thermal_zone0/temp").read_text().strip()
        value = round(int(raw) / 1000.0, 1)
    except Exception as exc:
        add_issue(issues, "warn", "temperature", "sensor unavailable: " + str(exc))
        return None

    if value >= 80.0:
        add_issue(issues, "error", "temperature", str(value) + " C (critical threshold 80 C)")
    elif value >= 70.0:
        add_issue(issues, "warn", "temperature", str(value) + " C (warning threshold 70 C)")
    return value


def check_disks(issues):
    root_pct = disk_percent("/")
    if root_pct >= 90.0:
        add_issue(issues, "error", "root-disk", "SD used at " + str(root_pct) + " %")
    elif root_pct >= 80.0:
        add_issue(issues, "warn", "root-disk", "SD used at " + str(root_pct) + " %")

    media_mounted = os.path.ismount(MEDIA_ROOT)
    media_pct = None
    if not media_mounted:
        add_issue(issues, "error", "media-mount", MEDIA_ROOT + " is not mounted")
    else:
        try:
            if os.stat(MEDIA_ROOT).st_dev == os.stat("/").st_dev:
                add_issue(
                    issues,
                    "error",
                    "media-mount",
                    MEDIA_ROOT + " shares the root filesystem",
                )
            media_pct = disk_percent(MEDIA_ROOT)
            if media_pct >= 90.0:
                add_issue(issues, "error", "media-disk", "USB used at " + str(media_pct) + " %")
            elif media_pct >= 80.0:
                add_issue(issues, "warn", "media-disk", "USB used at " + str(media_pct) + " %")
        except OSError as exc:
            add_issue(issues, "error", "media-disk", "cannot read " + MEDIA_ROOT + ": " + str(exc))
    return root_pct, media_pct, media_mounted


def check_smart(issues):
    try:
        if SMART_CACHE.exists():
            cached = json.loads(SMART_CACHE.read_text())
            ttl = SMART_TTL if cached.get("ok") else SMART_FAILURE_TTL
            if time.time() - float(cached.get("timestamp", 0)) < ttl:
                ok = cached.get("ok")
                detail = cached.get("detail", "")
                if ok is True:
                    return
                add_issue(issues, "error", "smart", detail or "SMART failed")
                return
    except Exception:
        pass

    result = run(["smartctl", "--json=o", "-H", SMART_DEVICE])
    ok = False
    detail = "smartctl unavailable"
    if result is not None:
        try:
            payload = json.loads(result.stdout or "")
            passed = (payload.get("smart_status") or {}).get("passed")
            if passed is True:
                ok = True
                detail = "SMART PASSED"
            elif passed is False:
                detail = "SMART FAILED"
            else:
                detail = "SMART status unavailable"
        except Exception:
            detail = "smartctl output unreadable"
            if (result.stderr or "").strip():
                detail += ": " + (result.stderr.strip().splitlines()[-1])

    try:
        SMART_CACHE.parent.mkdir(parents=True, exist_ok=True)
        temporary = SMART_CACHE.with_suffix(".tmp")
        temporary.write_text(json.dumps({"timestamp": time.time(), "ok": ok, "detail": detail}))
        os.chmod(temporary, 0o600)
        os.replace(temporary, SMART_CACHE)
    except OSError:
        pass
    if not ok:
        add_issue(issues, "error", "smart", detail)


def check_services(issues):
    failed = []
    result = run(["systemctl", "--failed", "--no-legend", "--plain"])
    if result is None:
        add_issue(issues, "error", "systemd", "systemctl unavailable")
    elif result.returncode == 0:
        for line in result.stdout.splitlines():
            fields = line.split()
            if fields and fields[0] in ("●", "*", "×"):
                fields = fields[1:]
            if fields:
                failed.append(fields[0])
    if failed:
        add_issue(issues, "error", "systemd", "failed units: " + ", ".join(sorted(set(failed))))

    for unit in UNITS:
        result = run(["systemctl", "is-active", unit])
        state = "unknown"
        if result is not None:
            state = (result.stdout or result.stderr or "unknown").strip()
        if state != "active":
            add_issue(issues, "error", "service", unit + ": " + state)


def check_http_services(issues):
    code, _ = http_get("http://127.0.0.1:8096/health")
    if code != 200:
        add_issue(issues, "error", "jellyfin", "healthcheck HTTP " + str(code or "unreachable"))

    code, _ = http_get("http://" + WEB_ADDRESS + ":5055/api/v1/status")
    if code != 200:
        add_issue(issues, "error", "seerr", "status API HTTP " + str(code or "unreachable"))

    code, _ = http_get("http://127.0.0.1:8282/")
    if code != 200:
        add_issue(issues, "error", "qbittorrent", "web UI HTTP " + str(code or "unreachable"))

    bazarr_key = os.environ.get("HOMEPAGE_VAR_BAZARR_API_KEY", "")
    if not bazarr_key:
        add_issue(issues, "error", "bazarr", "Bazarr API key missing")
    else:
        code, _ = http_get(
            "http://127.0.0.1:6767/api/system/status",
            {"X-API-KEY": bazarr_key},
        )
        if code != 200:
            add_issue(issues, "error", "bazarr", "status API HTTP " + str(code or "unreachable"))

    for name, url, env_name in ARR_HEALTH:
        key = os.environ.get(env_name, "")
        if not key:
            add_issue(issues, "error", name.lower(), "API key missing")
            continue
        code, body = http_get(url, {"X-Api-Key": key})
        if code != 200:
            add_issue(
                issues,
                "error",
                name.lower(),
                "health API HTTP " + str(code or "unreachable"),
            )
            continue
        try:
            items = json.loads(body)
        except Exception:
            add_issue(issues, "error", name.lower(), "invalid health response")
            continue
        if not isinstance(items, list):
            add_issue(issues, "error", name.lower(), "unexpected health response")
            continue
        for item in items:
            if not isinstance(item, dict):
                continue
            source = str(item.get("source", "")).strip()
            severity = "error" if str(item.get("type", "warning")).lower() == "error" else "warn"
            if source in ("UpdateCheck", "ServerSideNotificationService"):
                severity = "warn"
            message = str(item.get("message", "")).strip()
            text = (source + ": " + message) if source else message
            if text:
                add_issue(issues, severity, name.lower(), text)


def check_backup(issues):
    if not BACKUP_ENABLED:
        add_issue(issues, "warn", "backup", "Restic backup not configured")
        return "disabled"
    if not BACKUP_MARKER.exists():
        add_issue(issues, "error", "backup", "no successful backup yet")
        return "never"
    try:
        stamp = float(BACKUP_MARKER.read_text().strip())
    except Exception:
        stamp = BACKUP_MARKER.stat().st_mtime
    age_hours = max(0.0, (time.time() - stamp) / 3600.0)
    label = format(age_hours, ".1f") + " h"
    if age_hours >= BACKUP_ERROR_HOURS:
        add_issue(issues, "error", "backup", "last backup was " + label + " ago")
    elif age_hours >= BACKUP_WARN_HOURS:
        add_issue(issues, "warn", "backup", "last backup was " + label + " ago")
    return label


def send_telegram(message, sender=None):
    sender = sender or os.environ.get("HOMELAB_TELEGRAM_SEND", "")
    if not sender:
        print("homelab-health: telegram sender missing")
        return False
    try:
        result = subprocess.run(
            [sender],
            input=message,
            text=True,
            capture_output=True,
            timeout=20,
            check=False,
        )
    except Exception as exc:
        print("homelab-health: telegram send failed: " + str(exc))
        return False
    if result.returncode != 0:
        detail = (result.stderr or "").strip().splitlines()
        print(
            "homelab-health: telegram send failed: "
            + (detail[-1] if detail else "exit " + str(result.returncode))
        )
        return False
    return True


def load_notification_errors(state_path=None):
    state_path = Path(state_path or NOTIFY_STATE)
    try:
        data = json.loads(state_path.read_text())
        errors = data.get("errors", [])
        if isinstance(errors, list):
            return sorted(set(str(item) for item in errors))
    except Exception:
        pass
    return []


def save_notification_errors(errors, state_path=None, updated_at=None):
    state_path = Path(state_path or NOTIFY_STATE)
    updated_at = updated_at or datetime.datetime.now(datetime.timezone.utc).isoformat(
        timespec="seconds"
    )
    try:
        state_path.parent.mkdir(parents=True, exist_ok=True)
        temporary = state_path.with_suffix(".tmp")
        temporary.write_text(
            json.dumps(
                {
                    "errors": sorted(errors),
                    "updated_at": updated_at,
                },
                indent=2,
                sort_keys=True,
            )
            + "\n"
        )
        os.chmod(temporary, 0o600)
        os.replace(temporary, state_path)
    except OSError as exc:
        print("homelab-health: notification state write failed: " + str(exc))


def current_error_keys(issues):
    return sorted(
        set(
            issue["check"] + ": " + issue["message"]
            for issue in issues
            if issue["severity"] == "error"
        )
    )


def build_notification_message(hostname, stamp, current, previous, warnings, dashboard_url):
    new_errors = sorted(set(current) - set(previous))
    resolved = sorted(set(previous) - set(current))
    if not current and previous:
        return (
            "["
            + hostname
            + "] ERROR CLEARED ("
            + stamp
            + ")\nNo active errors ("
            + str(warnings)
            + " warnings remaining).\nDashboard: "
            + dashboard_url
            + "\n"
        ), []
    if not new_errors:
        lines = ["[" + hostname + "] ERROR PARTIALLY RESOLVED (" + stamp + ")"]
        lines.append("Resolved issues:")
        lines.extend("- " + item for item in resolved)
        lines.append("Active errors (" + str(len(current)) + "):")
        lines.extend("- " + item for item in current)
        lines.append("Dashboard: " + dashboard_url)
        return "\n".join(lines) + "\n", current
    lines = ["[" + hostname + "] ERROR (" + stamp + ")"]
    if new_errors == current and not resolved:
        lines.append("Active errors (" + str(len(current)) + "):")
        lines.extend("- " + item for item in current)
    else:
        if new_errors:
            lines.append("New issues:")
            lines.extend("- " + item for item in new_errors)
        if resolved:
            lines.append("Resolved:")
            lines.extend("- " + item for item in resolved)
        lines.append("Active errors (" + str(len(current)) + "):")
        lines.extend("- " + item for item in current)
    lines.append("Dashboard: " + dashboard_url)
    return "\n".join(lines) + "\n", current


def notify_errors(
    payload,
    issues,
    *,
    enabled=None,
    state_path=None,
    uptime_path=None,
    boot_grace_seconds=None,
    send_func=None,
    hostname=None,
    now=None,
    dashboard_url=None,
):
    enabled = NOTIFY_ENABLED if enabled is None else enabled
    if not enabled:
        return
    state_path = Path(state_path or NOTIFY_STATE)
    uptime_path = Path(uptime_path or UPTIME_FILE)
    boot_grace_seconds = NOTIFY_BOOT_GRACE_SECONDS if boot_grace_seconds is None else boot_grace_seconds
    send_func = send_func or send_telegram
    hostname = hostname or socket.gethostname()
    now = now or datetime.datetime.now().astimezone()
    dashboard_url = dashboard_url or DASHBOARD_URL

    try:
        uptime = float(uptime_path.read_text().split()[0])
    except Exception:
        uptime = None
    if uptime is not None and uptime < boot_grace_seconds:
        return

    current = current_error_keys(issues)
    previous = load_notification_errors(state_path)
    if current == previous:
        return

    message, next_state = build_notification_message(
        hostname,
        now.strftime("%Y-%m-%d %H:%M %Z"),
        current,
        previous,
        payload["warnings"],
        dashboard_url,
    )
    if send_func(message):
        save_notification_errors(next_state, state_path=state_path, updated_at=now.astimezone(datetime.timezone.utc).isoformat(timespec="seconds"))


def collect_health():
    issues = []
    temperature = check_temperature(issues)
    root_pct, media_pct, media_mounted = check_disks(issues)
    check_smart(issues)
    check_services(issues)
    check_http_services(issues)
    backup = check_backup(issues)

    errors = sum(1 for issue in issues if issue["severity"] == "error")
    warnings = sum(1 for issue in issues if issue["severity"] == "warn")
    status = "error" if errors else "warn" if warnings else "ok"
    status_label = {"ok": "OK", "warn": "WARNING", "error": "ERROR"}[status]
    return {
        "status": status,
        "status_label": status_label,
        "issues": len(issues),
        "errors": errors,
        "warnings": warnings,
        "temperature_c": temperature,
        "temperature": (format(temperature, ".1f") + " C") if temperature is not None else "n/a",
        "root_disk_pct": root_pct,
        "root_disk": format(root_pct, ".1f") + " %",
        "media_mounted": media_mounted,
        "media_disk_pct": media_pct,
        "media_disk": (format(media_pct, ".1f") + " %") if media_pct is not None else "missing",
        "backup": backup,
        "checked_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "details": issues,
    }


def write_status(payload):
    STATUS_DIR.mkdir(parents=True, exist_ok=True)
    temporary = STATUS_FILE.with_suffix(".tmp")
    temporary.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n")
    os.chmod(temporary, 0o644)
    os.replace(temporary, STATUS_FILE)


def main():
    payload = collect_health()
    write_status(payload)
    print(
        "homelab-health: "
        + payload["status"]
        + " ("
        + str(payload["errors"])
        + " errors, "
        + str(payload["warnings"])
        + " warnings)"
    )
    try:
        notify_errors(payload, payload["details"])
    except Exception as exc:
        print("homelab-health: notification error: " + str(exc))


if __name__ == "__main__":
    main()
