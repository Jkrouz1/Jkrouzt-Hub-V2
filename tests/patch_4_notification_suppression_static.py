#!/usr/bin/env python3
"""Patch 4: category-scoped, persistent notification suppression with restore controls."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
notifications = (ROOT / "UI/Notifications.luau").read_text(encoding="utf-8")
interface = (ROOT / "UI/Interface.luau").read_text(encoding="utf-8")
settings = (ROOT / "UI/SettingsPanel.luau").read_text(encoding="utf-8")
groups = (ROOT / "UI/SettingsGroups.luau").read_text(encoding="utf-8")
persistence = (ROOT / "Core/Persistence.luau").read_text(encoding="utf-8")
checks = {
    "Info and Success notifications receive a Never show again action": 'or "Never show again"' in notifications and 'normalized == "Info" or normalized == "Success"' in notifications,
    "warning and error notifications are never suppressible": 'local severityAllows = normalized == "Info" or normalized == "Success"' in notifications and 'handle.Level == "Info" or handle.Level == "Success"' in notifications,
    "explicit Critical and CanSuppress false flags are respected": 'configured.Critical ~= true' in notifications and 'configured.CanSuppress ~= false' in notifications and 'handle._options.Critical ~= true' in notifications,
    "notification keys are stable, sanitized category identifiers": 'local function notificationKey(value, title)' in notifications and 'return "category_" .. raw' in notifications,
    "suppressed notifications are filtered before creating a toast": 'pcall(options.IsSuppressed, key)' in notifications and 'if okSuppressed and suppressed == true then return nil end' in notifications,
    "custom notification actions coexist with suppression action": 'ToastAction' in notifications and 'ToastSuppress' in notifications and 'hasAction and 94 or 12' in notifications,
    "suppression connections are cleaned on dismiss and teardown": notifications.count('handle._suppressConnection:Disconnect()') >= 2 and '"_suppressConnection"' not in notifications,
    "runtime stores suppressed categories in persistent State": 'settings.notifications.suppressed' in interface and 'jk.State:Set("settings.notifications.suppressed", nextMap)' in interface,
    "state persistence sanitizes and saves the settings branch": 'local ROOT = "settings"' in persistence and 'jk.State:Get(ROOT)' in persistence,
    "Settings has a dedicated Notifications category": '"Notifications"' in groups and 'ranges.Notifications' in settings,
    "Settings displays suppressed categories and restores all": 'SUPPRESSED CATEGORIES' in settings and 'RESTORE SUPPRESSED' in settings and 'jk.State:Set("settings.notifications.suppressed", {})' in settings,
    "Settings summary updates when suppression state changes": 'scope:Subscribe(jk.State, "settings.notifications.suppressed", refreshSuppressedSummary)' in settings,
    "Reset saved preferences also clears suppressed categories": '"settings.notifications.suppressed"' in settings.split('Reset saved preferences', 1)[1].split('end); order += 1', 1)[0],
    "caller can supply a stable NotificationKey and opt out": 'configured.NotificationKey' in notifications and 'configured.CanSuppress ~= false' in notifications,
    "critical flag is retained when updating a toast": 'if values.Critical ~= nil then self._options.Critical = values.Critical end' in notifications,
}
for name, passed in checks.items(): print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{sum(checks.values())}/{len(checks)} Patch 4 assertions passed")
raise SystemExit(0 if all(checks.values()) else 1)
