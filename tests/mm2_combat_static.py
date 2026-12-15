"""MM2 patch: combat targeting, wall bang, traps, dodging, auto get safe, knife silent aim and chat commands."""
from pathlib import Path
import re
ROOT = Path(__file__).resolve().parents[1]
def read(path): return (ROOT / path).read_text()
combat = read("Features/MM2/Combat.luau")
pack = read("Games/66654135.luau")
data = read("UI/SupportedGamesData.luau")
assert '"Features/MM2/Combat"' in pack

names = set(re.findall(r'(?:Name = |toggleFeature\()"(MM2\w+)"', combat))
expected = {"MM2CombatTargets", "MM2KillInnocents", "MM2AlwaysKill", "MM2AlwaysShoot", "MM2AntiTrap",
            "MM2TrapESP", "MM2DodgeKnife", "MM2DodgeBullet", "MM2AutoGetSafe", "MM2KnifeSilentAim", "MM2AdminCommands",
            "MM2AutoGrabGun", "MM2AutoKillMurderer", "MM2AutoKillSheriff", "MM2NotifyRole", "MM2RoundTimer", "MM2Toys"}
assert names == expected, names ^ expected
mm2_data = data[data.index("Id = 66654135"):data.index("Id = 3109731140")]
for name in expected: assert f'Name = "{name}"' in mm2_data, name

# Targeting: single target, always-targets A/B, sheriff shot, murderer kill, innocents only
for token in ["settings.mm2.combat.single", "settings.mm2.combat.pickA", "settings.mm2.combat.pickB", "local function shootPlayer(",
              "local function killPlayer(", 'role ~= "Murderer" and role ~= "Sheriff" and role ~= "Hero"']:
    assert token in combat, token
# Wall bang was removed (it could not work client-side)
assert "wallBang" not in combat and "WallBang" not in combat and "WallBang" not in data
# Auto grab / auto kill / role / timer / toys
for token in ["local function findGunDrop(", "local function autoGrabGun(", "local function autoKillMurderer(", "local function autoKillSheriff(",
              "local function notifySelfRole(", 'FindFirstChild("RoundTimerPart")', "FindFirstChildWhichIsA(\"SurfaceGui\", true)",
              '"ReplicateToy"', 'FindFirstChild("Toys")', "TOY_FALLBACK", "selectedToyKey"]:
    assert token in combat, token
assert combat.count('{ "') >= 62  # fallback toy table carries all 62 supplied toys
# Dodge bullet is driven by the GunFired remote event
for token in ['"WeaponService"', '"GunFired"', "event.OnClientEvent", "hitPart:IsDescendantOf(character)"]:
    assert token in combat, token

# Round Timer: check the SurfaceGui's real content first, then display it verbatim (no guessed reformatting)
for token in ["local function roundTimerSurface(", "local function readRoundTimerContent(", "if not roundTimerSurface() then",
              'label.Text = "Waiting for timer..."', "label.Text = content"]:
    assert token in combat, token
# Toys: a nil (or false) server reply is a failure, not a silent success
for token in ["if result == nil then return false,", "if result == false then return false,"]:
    assert token in combat, token
# Traps, dodging, safety
assert 'inst.Name == "Trap"' in combat and "Highlight" in combat and '"ThrowingKnife"' in combat
assert "SAFE_TRIGGER, SAFE_RETURN, SAFE_STAY = 5," in combat
for token in ['state, stayFrom = "away", nil', "teleport(previous)", "escapePoint(mRoot.Position, root.Position)"]:
    assert token in combat, token
# Silent aim is hook-based and consent gated
assert "hookConsent" in combat and "hookmetamethod" in combat and 'name == "KnifeThrown" or name == "Throw"' in combat
# Chat commands
for token in ['command == "kill"', 'command == "fling"', 'command == "give" and lowered == "gun"', 'command == "reveal"',
              'lowered == "murderer"', 'lowered == "sheriff"', "settings.mm2.admin.prefix", "me.Chatted", "TextChatService"]:
    assert token in combat, token
print("MM2 combat static checks passed (18 features)")
