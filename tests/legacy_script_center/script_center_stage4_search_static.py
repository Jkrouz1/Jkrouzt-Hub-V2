from pathlib import Path
root=Path(__file__).resolve().parents[1]
panel=(root/"UI"/"ScriptCenterPanel.luau").read_text(encoding="utf-8")
checks={
 "service-specific discovery hero":"SCRIPTBLOX  /  DISCOVERY" in panel and "Find your next script." in panel,
 "search supports game and creator terms":"Search scripts, games, creators..." in panel,
 "all five provider filters retained":all(x in panel for x in ["Key","Verified","Universal","Patched","Mode"]),
 "sort controls retained":"SORT · " in panel and "sortBy=" in panel,
 "save destination selector retained":"Save to: " in panel and "session.SaveTarget" in panel,
 "static third-party safety warning retained":"THIRD-PARTY CONTENT · REVIEW BEFORE USE" in panel and "Provider verification is not a Jkrouzt safety review." in panel,
 "ScriptBlox attribution retained":"Powered by ScriptBlox.com" in panel,
 "provider artwork uses native fallback":"ResultArtwork" in panel and "item.image" not in panel,
 "source preview retained":"SOURCE PREVIEW · " in panel and "session.Code.Source" in panel,
 "missing inline source handled":"did not include source text" in panel,
 "copy action retained":"Copied source to clipboard." in panel,
 "save action retained":"saveScript(jk,item" in panel,
 "execution still uses security gateway":'jk.Security:Execute({Kind="source"' in panel,
 "no automatic execution path":"session.Results = payload.result.scripts" in panel and "loadstring" not in panel,
 "pagination retained":'label(pager,"PAGE "..session.Page' in panel and "PREVIOUS" in panel and "NEXT" in panel,
 "empty and loading states present":"READY TO DISCOVER" in panel and "SEARCHING SCRIPTBLOX" in panel,
 "filter rows do not overlap sort controls":"local filters=card(parent,212,T)" in panel and "sort.Position=UDim2.fromOffset(12,168)" in panel,
}
failed=[name for name,ok in checks.items() if not ok]
for name,ok in checks.items(): print(("PASS " if ok else "FAIL ")+name)
if failed: raise SystemExit(1)
print(f"Script Center Stage 4 Search checks passed ({len(checks)}/{len(checks)}).")
