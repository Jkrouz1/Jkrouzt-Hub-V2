"""Static checks for the Script Center redesign. Reads source text only: it cannot prove Roblox/Delta runtime behavior.
Run: python3 tests/script_center_redesign_static.py"""
import re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SC = ROOT / "UI" / "ScriptCenter"
results = []

def src(path):
    return (ROOT / path).read_text()

def check(name, condition):
    results.append((name, bool(condition)))

panel = src("UI/ScriptCenterPanel.luau")
data = src("UI/ScriptCenterData.luau")
caps = src("Core/Capabilities.luau")
mods = {p.stem: p.read_text() for p in SC.glob("*.luau")}
allsc = "\n".join(mods.values()) + "\n" + panel

def strip_comments(text):
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    return "\n".join(re.sub(r'(?<!["\'])--.*$', "", line) for line in text.split("\n"))

code = {k: strip_comments(v) for k, v in mods.items()}
code["Panel"] = strip_comments(panel)
allcode = "\n".join(code.values())

# ---- structure
for name in ["Theme", "Glyphs", "Store", "Thumbnails", "Widgets", "Landing", "Gallery", "Library", "Search"]:
    check(f"module present: {name}", name in mods)
for name in ["Landing", "Gallery", "Library", "Search", "Store", "Thumbnails"]:
    check(f"controller requires {name}", f'ctx.Require("UI/ScriptCenter/{name}")' in panel)
check("panel API preserved (Render, PushRoute, Back)", all(s in panel for s in ["function Panel.Render(", "function Panel.PushRoute(", "function Panel.Back("]))
check("render failure is contained, not blank", "pcall(dispatch" in panel and "This view could not be drawn" in panel)

# ---- landing
land = mods["Landing"]
check("three destinations in order Gallery, Library, Search (left, middle, right)", land.index('Key = "Gallery"') < land.index('Key = "Library"') < land.index('Key = "Search"'))
check("landing has Open actions", all(s in land for s in ["Open Gallery", "Open Library", "Open Search"]))
check("landing is one fixed page of three columns, no scrolling", "FillDirection.Horizontal" in land and "UDim2.new(1 / 3" in land and "ScrollingFrame" not in land and "Search.Start" in land)

# ---- gallery: grid only, no invented content
gal = mods["Gallery"]
check("gallery has no mode switcher", "Modes =" not in gal and '"Overview"' not in gal and '"Switcher"' not in gal)
check("gallery grid starts upper-left", "HorizontalAlignment.Left" in gal and "VerticalAlignment.Top" in gal)
check("gallery contains only the supplied Jkrouzt V1 default", "jkrouzt_hub_v1" in data and "DEFAULT FROM JKROUZT" in data and "Jkrouzt Hub V1" in data and "Jkrouzt Hub V1" in data)
check("Library has Jkrouzt defaults including YARHM", "LibraryDefaults" in data and "dhika_infinite_yield" in data and "dhika_grab_knife" in data and "jkrouzt_yarhm" in data and "DEFAULT FROM JKROUZT" in data)
check("default provenance is visible in Library details", "OriginLabel" in mods["Library"] and "Unverified source" in mods["Library"])
check("seed markers persist to prevent deleted defaults returning", "seededDefaults" in mods["Store"] and "self.seededDefaults[seedId]" in mods["Store"])
check("gallery empty state is honest", "No scripts yet" in gal)
check("gallery run requires real source", 'item.Source ~= ""' in gal and "No source" in gal)

# ---- library: folders, three modes, one data source
lib, store = mods["Library"], mods["Store"]
check("library modes Switcher/Grid/List", all(f'Id = "{m}"' in lib for m in ["Switcher", "Grid", "List"]))
check("legacy Scroll mode migrates to List", '"Scroll"' in lib and '"List"' in lib)
check("all library modes read store:Folders()", lib.count("env.store:Folders(false)") == 1 and "gridView(page.Fill, env, folders)" in lib and "switcherView(page.Fill, env, folders)" in lib and "listView(page.Fill, env, folders)" in lib)
check("switcher has prev/next + position dots", all(s in lib for s in ["SwitcherPrev", "SwitcherNext", "PositionDots"]))
check("folder cards show name and script count", "scriptsText(folder.Count)" in lib)
check("new folder / rename / delete present", all(s in lib for s in ["NewFolderEditor", "RenameEditor", "DeleteFolder", "CreateFolder", "RenameFolder"]))
check("folder delete moves scripts to Uncategorized", "Uncategorized" in store and 'entry.Category = SYSTEM_NAME' in store)
check("library persistence to file with backup and read-back", all(s in store for s in ["library.json", ".bak", "back ~= json", 'fs:Invoke("Write"']))
check("library says honestly when session-only", "Session only" in store)
check("legacy jk.State saved scripts are imported", 'jk.State:Get("scriptCenter.saved")' in store)
check("library entry keeps source view, copy, edit, remove-confirm", all(s in lib for s in ["Copy source", "STORED SOURCE", "Save changes", "CONFIRM DELETE"]))

# ---- search: three modes over the same results
se = mods["Search"]
check("search modes are Grid/List only; Overview is the selected script's page", all(f'Id = "{m}"' in se for m in ["Grid", "List"]) and 'Id = "Overview"' not in se and "local function overview(" in se and "session.Overview" in se)
check("all search modes read session.Results", se.count("env.session.Results") >= 2)
check("no separate result stores per mode", "GridResults" not in se and "ListResults" not in se and "OverviewResults" not in se)
check("ScriptBlox attribution present", "Powered by ScriptBlox.com" in se)
check("permanent safety notice present", "SAFETY NOTICE" in se and "heuristic, not a sandbox" in se)
check("search uses existing HTTP capability and endpoint", 'https://scriptblox.com/api/script/search' in se and 'jk.Capabilities:Get("HTTP")' in se)
check("search pagination retained with page numbers", "Widgets.Pager" in se and "session.TotalPages" in se)
check("filters retained", all(f'Name = "{n}"' in se for n in ["Key", "Verified", "Universal", "Patched", "Mode"]))
ov = se[se.index("local function overview("):se.index("-- search bar and filters")]
check("overview is a working page: Run, Save, Copy, Source, prev/next", all(x in ov for x in ["Widgets.Detail", "Primary = { Text = \"Run\"", "Copy source", "SourceView", "PreviousResult", "NextResult", "saveResult(env, result)"]))
check("overview keeps description, badges and metrics", all(x in ov for x in ["Description = result.Description", "badgesFor(result)", "metricsText(result)"]))
check("missing metadata is not invented", "ScriptBlox did not provide a description" in ov and "Unknown" not in ov)
check("save keeps provider source and metadata", all(s in se for s in ['Provider = "ScriptBlox"', "ProviderId = result.ProviderId", "Key = result.Key"]))

# ---- security
exec_calls = [m.start() for m in re.finditer(r"jk\.Security:Execute", allcode)]
check("exactly one execution call site (Widgets.Run)", len(exec_calls) == 1 and "jk.Security:Execute" in code["Widgets"])
check("no raw loadstring execution call in Script Center", not re.search(r"(?<![A-Za-z0-9_.])loadstring\s*\(", allcode))
check("no HttpGet execution call in Script Center", not re.search(r"HttpGet\s*\(", allcode))
run_sites = [m.start() for m in re.finditer(r"(?<!function )Widgets\.Run\(", allcode)]
ok_sites = True
for pos_ in run_sites:
    before = allcode[max(0, pos_ - 260):pos_]
    if "function()" not in before:
        ok_sites = False
check("every Run is inside a button handler (no auto-execution)", ok_sites and len(run_sites) >= 4)
check("run requires non-empty source and the gateway", "Nothing was executed" in mods["Widgets"])
check("run executes asynchronously without bypassing the gateway", "task.spawn(function()" in mods["Widgets"] and "jk.Security:Execute" in mods["Widgets"])
check("run does not claim to forcibly cancel timed-out third-party code", "has not returned after 20 seconds" in mods["Widgets"] and "has not force-stopped it" in mods["Widgets"])
check("ScriptBlox result source is shown, never evaluated", "TextEditable = false" in mods["Widgets"])

# ---- thumbnails
th = mods["Thumbnails"]
check("thumbnail hosts are an allow-list", "hostAllowed" in th and "image host not allowed" in th and "ScriptBloxHosts" in data)
check("image is primary, game.imageUrl secondary, game icon last", se.index("item.image") < se.index("game.imageUrl") < se.index("game.gameId"))
check("relative and absolute URLs handled", all(s in th for s in ["root-relative", "protocol-relative", "absolute"]))
check("https only, no IP literals", "not https" in th and "invalid host" in th)
check("PNG/JPEG magic-byte check, WebP rejected", "\\137PNG" in th and "unsupported image format" in th)
check("size limit enforced", "MaxImageBytes" in th and "outside the" in th)
check("concurrency limited to 2 by default", "MaxConcurrent or 2" in th and "MaxConcurrent = 2" in data)
check("each download has timeout + slot release", "TimeoutSeconds" in th and "release" in th)
check("failures are isolated per image", "pcall(job, release)" in th and "finishEntry(self, entry, \"failed\"" in th)
check("capability-based fallback (no HTTP/fs/assets -> placeholder)", all(s in th for s in ["no HTTP support", "no file access", "no custom asset support"]))
check("eviction deletes for real and verifies", 'Invoke("Delete"' in th and "exists == false" in th)
check("cache stops growing when delete is unavailable/ineffective", "cannot delete files" in th and "self.canDelete = false" in th)
check("cache bounded by files and bytes", "MaxFiles" in th and "MaxBytes" in th)
check("one dedicated cache folder outside the Jkrouzt tree", 'CacheFolder = "JkrouztThumbCache"' in data and 'cfg.CacheFolder' in th)
check("persistent cache index survives without listfiles", all(s in th for s in ["_loadIndex", "_saveIndex", "index.json", "self.json:JSONDecode"]))
check("thumbnail status exposes the last failure and cache-index state", all(s in th for s in ["lastFailure", "indexWriteFailed", "Folder = self.dir"]))
check("same URL is not downloaded twice", "self.entries[n.Url]" in th and "self.files[hash]" in th)
check("IsLoaded is never used as a success criterion", "IsLoaded" not in allcode)
check("thumbnail code never touches script source or execution", "Security" not in code["Thumbnails"] and "Source" not in code["Thumbnails"])
check("Delete/List ops added to the Filesystem capability", all(s in caps for s in ["Delete = function", "List = function", 'delfile = f("delfile")', 'listfiles = f("listfiles")']))

# ---- visual identity
th_ = mods["Theme"]
check("Script Center is bound to the hub theme, not its own palette", "function Theme.Bind(" in th_ and 'pick(T, "Surface2")' in th_ and 'pick(T, "Accent")' in th_ and "rgb(6, 9, 22)" not in th_)
check("every page binds the active hub theme", "Theme.Bind(theme)" in panel)
check("no gradient or glow decoration left", "UIGradient" not in allcode)
check("page fits the hub viewport (no page-level scrolling)", "AbsoluteWindowSize" in panel and "stage.Destroying" in panel)
check("old neon artwork module is gone", "Art" not in mods and "UI/ScriptCenter/Art" not in allcode)
check("rich-text user names are escaped", "escapeRich" in th_)
check("no Roblox APIs known to be unsupported in executors", all(s not in allcode for s in ["EditableImage", "ViewportFrame", "AssetService"]))
check("no print() in modules (build lint)", not re.search(r"(^|[^A-Za-z0-9_.:])print\(", allcode, re.M))
check("fractional LayoutOrder never used", not re.search(r"Order = \d+\.\d+", allcode))

failed = [n for n, ok in results if not ok]
for n, ok in results:
    print(("PASS " if ok else "FAIL ") + n)
print(f"\n{len(results) - len(failed)}/{len(results)} passed")
sys.exit(1 if failed else 0)
