from pathlib import Path
root = Path(__file__).resolve().parents[1]
panel = (root / "UI" / "ScriptCenterPanel.luau").read_text(encoding="utf-8")
checks = {
    "saved entry details route is supported": '"EntryIndex:"' in panel and 'renderLibraryEntry(parent,T,jk,opts' in panel,
    "folder rows expose management action": '"MANAGE"' in panel,
    "source is shown in read-only code field": 'Name="SavedScriptSource"' in panel and 'TextEditable=false' in panel,
    "source copy uses clipboard capability": 'clip:Invoke("Set",entry.Source)' in panel,
    "metadata title can be edited": 'Name="SavedScriptTitle"' in panel and 'clone.Title=title' in panel,
    "metadata title cannot be blank": 'if title=="" then notify' in panel,
    "folder can be changed": 'FOLDER · ' in panel and 'clone.Category=categories[nextCategory]' in panel,
    "folder options derive from library taxonomy": 'for _,cat in ipairs(Data.Library or {})' in panel,
    "metadata updates persist to state": 'jk.State:Set("scriptCenter.saved", entries)' in panel,
    "delete requires a second confirmation": 'session.DeleteConfirm~=deleteKey' in panel and 'CONFIRM DELETE' in panel,
    "delete removes only selected saved entry": 'if i~=index then updated[#updated+1]=item end' in panel,
    "delete returns to parent route": 'Panel.Back(); if opts and opts.Rerender' in panel,
    "duplicate provider listing saves are blocked": 'This ScriptBlox listing is already in your Library.' in panel,
    "new saved entries receive distinct local IDs": 'entry.Id = entry.Id .. "_" .. tostring(entry.SavedAt)' in panel,
    "saved source is not directly executed from library": 'jk.Security:Execute' not in panel[panel.find('local function renderLibraryEntry'):panel.find('local function renderLibrary(parent')],
    "search execution gateway remains intact": 'jk.Security:Execute({Kind="source"' in panel,
    "saved entry route uses index for legacy duplicate IDs": '"LibraryFolder:EntryIndex:"..tostring(_)' in panel,
}
failed=[name for name,ok in checks.items() if not ok]
for name,ok in checks.items(): print(("PASS " if ok else "FAIL ")+name)
if failed: raise SystemExit(1)
print(f"Script Center Stage 5 management checks passed ({len(checks)}/{len(checks)}).")
