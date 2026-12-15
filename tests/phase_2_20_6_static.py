#!/usr/bin/env python3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
core = (ROOT / "Core/ClientProtection.luau").read_text()
panel = (ROOT / "UI/GameRiskPanel.luau").read_text()
settings = (ROOT / "UI/SettingsPanel.luau").read_text()
home = (ROOT / "UI/HomeDashboard.luau").read_text()
checks = {
    "client protection core exists": (ROOT / "Core/ClientProtection.luau").is_file(),
    "risk panel exists": (ROOT / "UI/GameRiskPanel.luau").is_file(),
    "Settings renders risk panel inside Security group": 'local GameRiskPanel = ctx.Require("UI/GameRiskPanel")' in settings and 'order = GameRiskPanel.Render(parent, jk, theme, scope, order)' in settings,
    "Home quick action exposes Game Risk Check": '"Game Risk Check"' in home and "ClientProtection.Assess(jk)" in home,
    "assessment is user initiated and reads LogService history": 'function ClientProtection.Assess(jk)' in core and 'GetLogHistory()' in core,
    "log scan is bounded to 500 entries": "MAX_LOG_ENTRIES = 500" in core and "ClientProtection.MAX_LOG_ENTRIES" in core,
    "kick wording is reported as a heuristic signal": 'Id = "kick"' in core and "keyword heuristics" in core,
    "ban and anti-cheat wording are weak signals": 'Id = "ban"' in core and 'Id = "anticheat"' in core,
    "warnings and errors are counted": "result.Warnings += 1" in core and "result.Errors += 1" in core,
    "unavailable log access is not reported as clean": 'report.Status = "limited_visibility"' in core,
    "no signal result explicitly is not a safety clearance": "This is not a safety clearance" in core,
    "source review scope is explicitly limited to Jkrouzt gateway": "source loaded through Jkrouzt's gateway only" in core,
    "local Kick and remote causality are explicitly unobservable": "local Player:Kick calls" in core and "remote-to-LocalScript causality" in core,
    "server anti-cheat and moderation are explicitly unobservable": "server anti-cheat logic" in core and "server kick/ban decisions" in core,
    "no remote invocation or interception added": all(token not in core for token in ("FireServer", "hookmetamethod", "hookfunction", "getrawmetatable")),
    "check does not upload report data": "No report data is uploaded" in core and "Request(" not in core,
    "panel labels itself diagnostic and non-guaranteed": "diagnostics, not an anti-cheat bypass or safety guarantee" in panel,
    "panel runs only after explicit button click": 'b.button(card, "RunGameRiskCheck"' in panel and "ClientProtection.Assess(jk)" in panel,
    "panel presents visibility limits": '"VISIBILITY LIMITS"' in panel,
    "panel explains source gateway scope": '"WHAT THE EXISTING SECURITY GATEWAY COVERS"' in panel,
    "runtime harness exists": (ROOT / "tests/phase_2_20_6_runtime.spec.luau").is_file(),
}
failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{len(checks) - len(failed)}/{len(checks)} static assertions passed")
raise SystemExit(1 if failed else 0)
