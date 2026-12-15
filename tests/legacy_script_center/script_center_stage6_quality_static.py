from pathlib import Path
root = Path(__file__).resolve().parents[1]
panel = (root / "UI" / "ScriptCenterPanel.luau").read_text(encoding="utf-8")
checks = {
    "all saved-entry reads use the normalizer": 'local function getSavedEntries(jk)' in panel and 'jk.State:Get("scriptCenter.saved")' in panel and panel.count('getSavedEntries(jk)') >= 3,
    "non-table collection is recovered as empty": 'if type(raw)~="table" then' in panel and 'jk.State:Set("scriptCenter.saved",{})' in panel,
    "malformed non-table entries are discarded": 'if type(value)=="table" then' in panel and 'else\n            changed=true\n        end' in panel,
    "sparse numeric collection keys are sorted": 'table.sort(keys)' in panel and 'for position,key in ipairs(keys) do' in panel and 'if key~=position then changed=true end' in panel,
    "unknown entry metadata is preserved": 'for key,field in pairs(value) do entry[key]=field end' in panel,
    "legacy identifiers receive stable fallback": 'normalizeString("Id", "legacy_"..tostring(#clean+1))' in panel,
    "legacy titles receive fallback": 'normalizeString("Title", "Untitled script")' in panel,
    "legacy source values are type checked": 'normalizeString("Source", "")' in panel,
    "legacy categories receive fallback": 'normalizeString("Category", "Uncategorized")' in panel,
    "normalized records are persisted": 'if changed then jk.State:Set("scriptCenter.saved",clean) end' in panel,
    "folder counts ignore category casing": 'tostring(item.Category or "Uncategorized"):lower()==tostring(id):lower()' in panel,
    "library keeps shared collection for all views": 'local total=#saved' in panel and 'session.LibraryView=="Grid"' in panel and 'session.LibraryView=="Scroll"' in panel and 'session.LibraryView=="Switcher"' in panel,
    "source inspection remains read-only": 'Name="SavedScriptSource"' in panel and 'TextEditable=false' in panel,
    "saved-source route does not execute source": 'jk.Security:Execute' not in panel[panel.find('local function renderLibraryEntry'):panel.find('local function renderLibrary(parent')],
    "search execution still uses security gateway": 'jk.Security:Execute({Kind="source"' in panel,
    "search attribution remains present": 'Powered by ScriptBlox.com' in panel,
    "search safety notice remains present": 'SAFETY NOTICE · THIRD-PARTY CONTENT · REVIEW BEFORE USE' in panel and 'may contain unsafe, malicious, outdated, or incompatible code' in panel,
    "back navigation remains available": 'function Panel.Back()' in panel and 'ScriptCenterBackHeader' in panel,
}
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items(): print(("PASS " if ok else "FAIL ") + name)
if failed: raise SystemExit(1)
print(f"Script Center Stage 6 quality checks passed ({len(checks)}/{len(checks)}).")
