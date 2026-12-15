from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
vault = (ROOT / "Core/ToolVault.luau").read_text()
feature = (ROOT / "Features/Universal/ToolUtilities.luau").read_text()
registry = (ROOT / "Core/ToolRegistry.luau").read_text()
checks = {
    "dedicated temporary ToolVault module exists": (ROOT / "Core/ToolVault.luau").exists(),
    "Vault is explicitly session-only and not DataStore-backed": "session-only" in vault and "No DataStore" in vault,
    "Vault stores actual Tool instances without cloning": "self.Records[tool]" in vault and "Clone(" not in vault,
    "Vault accepts only direct local Backpack or Character ownership": "parent == backpack" in vault and "parent == character" in vault,
    "Workspace and other-player Tools are rejected": "Workspace and other-player Tools are not eligible" in vault,
    "Vault capacity is bounded to 20 total records": "local MAX_STORE = 20" in vault and "math.clamp" in vault and "self:GetStats().Total >= self.MaxStore" in vault,
    "temporary Folder is parented under LocalPlayer": 'instance.Parent = player' in vault and 'Jkrouzt_ToolVault' in vault,
    "registry registers Vault as a dedicated location": 'RegisterContainer("JkrouztToolVault", folder, "Vault", "Stored")' in vault,
    "storage verifies parent change and reports failure": "safeSetParent" in vault and "Storage failed" in vault,
    "original parent and location are tracked per instance": "OriginalParent = originalParent" in vault and "OriginalLocation = location" in vault,
    "StoreMany is duplicate-safe and bounded": "function ToolVault:StoreMany(tools)" in vault and "stats.Duplicates += 1" in vault and "self:GetStats().Total >= self.MaxStore then break" in vault,
    "restore refuses to overwrite unexpected external parent": "refusing to overwrite its current parent" in vault,
    "restore falls back to Backpack if original parent unavailable": 'getBackpack(self.Player)' in vault,
    "respawned Character parent is not reused": 'record.OriginalParent ~= currentCharacter' in vault,
    "restore all reports partial failures": "function ToolVault:RestoreAll()" in vault and "stats.Failed += 1" in vault,
    "remove from Vault restores rather than destroys Tool": "function ToolVault:Remove(value)" in vault and "self.Records[tool] = nil" in vault and "tool:Destroy()" not in vault and "Tool was moved outside the Vault; refusing to overwrite its current parent." in vault,
    "teardown preserves folder if restoration fails or untracked children remain": "Never destroy the Folder or stored Tools" in vault and "if stats and stats.Failed == 0 then" in vault and "untracked children" in vault,
    "registry live summary includes Vault count": 'counts.Vault or 0' in feature,
    "UI exposes selected and all-owned storage": "STORE SELECTED" in feature and "STORE ALL OWNED" in feature,
    "UI exposes single and all restoration": "RESTORE SELECTED" in feature and "RESTORE ALL" in feature,
    "UI exposes non-destructive remove from Vault": "REMOVE FROM VAULT" in feature and "restore to Backpack" in feature,
    "unavailable records can be cleared without touching surviving Tools": "function ToolVault:ForgetUnavailableAll()" in vault and "CLEAR UNAVAILABLE RECORDS" in feature and "No surviving Tool instances were changed" in vault,
    "Vault list is instance-ID based": "vaultSelectedToolId" in feature and "entry.Id" in feature,
    "feature initializes Vault with registry": 'ToolVault.new(player(), registry' in feature,
    "Vault initialization failures are surfaced": "vaultInitError" in feature and "Vault initialization failed" in feature,
    "feature attempts safe restoration on destroy": "vault:Destroy()" in feature,
    "persisted Vault selector IDs are cleared on launch": 'state:Set("settings.tools.vaultSelectedToolId", nil)' in feature,
    "runtime test specification exists": (ROOT / "tests/m5_tool_vault_runtime.spec.luau").exists(),
}
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS " if ok else "FAIL ") + name)
print(f"M5 Tool Vault static checks: {len(checks)-len(failed)}/{len(checks)} passed")
if failed:
    raise SystemExit(1)
