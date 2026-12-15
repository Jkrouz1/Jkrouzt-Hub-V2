#!/usr/bin/env python3
"""Patch 2 corrective contract: command-only activation, no mobile launcher."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
read = lambda path: (ROOT / path).read_text(encoding="utf-8")
panel = read("Admin/UI/Panel.luau")
commands = read("Admin/Commands/Core.luau")
model = read("Admin/CommandBarModel.luau")
init = read("Admin/Init.luau")
admin_readme = read("Admin/README.md")
checks = {
    "full command bar is hidden on initial mount": 'Name = "AdminCommandBar"' in panel and 'Visible = false' in panel.split('Name = "AdminCommandBar"', 1)[1].split('local inputStroke', 1)[0],
    "lite command bar is hidden on initial mount": 'Name = "AdminCommandBarLite"' in panel and 'Visible = false' in panel.split('Name = "AdminCommandBarLite"', 1)[1].split('local dragHandle', 1)[0],
    "no persistent mobile CMD launcher is created": all(token not in panel for token in ('AdminCommandToggle', 'touchToggle', 'updateTouchToggle', 'Text = "CMD"')),
    "full bar retains separate minimize, restore, and close controls": all(f'Name = "{name}"' in panel for name in ("Minimize", "Restore", "Close")),
    "lite bar retains separate minimize, restore, and close controls": 'Name = "RestoreLite"' in panel and panel.count('Name = "Minimize"') >= 2 and panel.count('Name = "Close"') >= 2,
    "X closes by hiding the full bar, not by minimizing it": 'connect(close.Activated, function() setFullOpen(false) end)' in panel and 'connect(close.Activated, function() setFullMinimized(true)' not in panel,
    "X closes the lite bar, not by minimizing it": 'connect(miniClose.Activated, function() setLiteOpen(false) end)' in panel and 'connect(miniClose.Activated, function() setLiteMinimized(true)' not in panel,
    "lite bar supports pointer and touch dragging": all(token in panel for token in ("dragHandle.InputBegan", "dragHandle.InputChanged", "uis.InputChanged", "UserInputType.Touch")),
    "both presentations share one CommandBarModel": panel.count('CommandBarModel.new(') == 1 and 'local model = CommandBarModel.new' in panel,
    "both presentations submit through the shared model and Admin engine": 'model:EnsurePrefix(text)' in panel and 'model:Submit(normalized)' in panel and 'admin.Engine:OnResult(showResult)' in panel,
    "cmdbar opens the full presentation": 'Name = "cmdbar"' in commands and 'admin.OpenBar()' in commands,
    "cmdbar2 opens the lite presentation": 'Name = "cmdbar2"' in commands and 'admin.OpenBar2()' in commands,
    "F4 cannot open the bar; Escape remains a close shortcut": 'KeyCode.F4' not in panel and 'Enum.KeyCode.Escape' in panel,
    "no launcher is documented and activation is command-only": 'no mobile CMD launcher is created' in admin_readme and '`;cmdbar`' in admin_readme and '`;cmdbar2`' in admin_readme,
    "shared command model remains presentation-neutral": 'presentation-neutral' in model and 'function Model:Submit(text)' in model,
    "Admin init still mounts the panel through the shared Admin runtime": 'AdminPanel.Mount(env, jk.Admin, scope)' in init,
    "built-in command count invariant includes cmdbar2": 'registry:Count() ~= 101' in init and 'expected 101 built-ins' in init,
}
for name, passed in checks.items(): print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{sum(checks.values())}/{len(checks)} Patch 2 corrective assertions passed")
raise SystemExit(0 if all(checks.values()) else 1)
