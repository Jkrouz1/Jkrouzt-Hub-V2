from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
controller = (ROOT / "Core/SharedReach.luau").read_text()
admin = (ROOT / "Admin/Commands/Expansion.luau").read_text()
combat = (ROOT / "Features/Universal/SharedReach.luau").read_text()
universal = (ROOT / "Games/Universal.luau").read_text()

checks = {
    "one shared controller is the source of truth": 'ctx.Require("Core/SharedReach")' in admin and 'ctx.Require("Core/SharedReach")' in combat,
    "controller captures original handle size once": 'record = { Size = handle.Size, Tool = tool }' in controller,
    "repeated scale applies to original size, not compounded size": 'handle.Size = record.Size * scale' in controller,
    "scale is bounded from 1x to 5x": 'scale < MIN_SCALE or scale > MAX_SCALE' in controller and 'local MIN_SCALE, MAX_SCALE = 1, 5' in controller,
    "controller only selects equipped Tool Handle": 'child:IsA("Tool")' in controller and 'handle:IsA("BasePart")' in controller,
    "controller restores original size": 'handle.Size = record.Size' in controller,
    "controller offers session-wide reset": 'function SharedReach.ResetAll()' in controller,
    "controller does not invoke remotes or modify character hitboxes": 'FireServer' not in controller and 'FireClient' not in controller and 'HumanoidRootPart' not in controller,
    "Admin reach command delegates to shared controller": 'SharedReach.Apply(player,a[1])' in admin,
    "Admin resetreach command delegates to shared controller": 'SharedReach.Reset(localPlayer(ctx))' in admin,
    "Admin resettool restores shared Reach baseline after other Tool properties": 'restored += SharedReach.ResetAll()' in admin,
    "Combat page uses the same controller": 'SharedReach.Apply(localPlayer(), scale)' in combat and 'SharedReach.Reset(localPlayer())' in combat,
    "Combat UI clearly identifies visual-only scope": 'Visual only' in combat and 'server hit range' in combat,
    "Combat module is registered in universal pack": '"Features/Universal/SharedReach"' in universal,
    "feature is off by default": 'DefaultState = false' in combat,
}

for label, passed in checks.items():
    print(("PASS" if passed else "FAIL") + " " + label)

if not all(checks.values()):
    raise SystemExit(1)
print(f"{len(checks)} static assertions passed")
