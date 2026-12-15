-- Core/ESPSettings: pure, bounded configuration normalization for the unified ESP controller.
-- There is one ESP. `Mode` is a legacy field kept only so old saved settings and callers still normalize; the controller ignores it.
local Settings={}
local function clamp(value,low,high) return math.min(high,math.max(low,value)) end
local function hex(value,default)
	if type(value)~="string" then return default end
	local h=value:gsub("#",""); if #h==3 then h=h:gsub("(%x)","%1%1") end
	if #h~=6 or not h:match("^%x%x%x%x%x%x$") then return default end
	return "#"..h:upper()
end
Settings.BASE="settings.visual.esp"
-- { ConfigKey, state sub-path, default } for every boolean option.
Settings.Flags={
	{"Players","players",true},{"Entities","entities",false},
	{"Names","names",true},{"Health","health",true},{"Distance","distance",false},{"Team","team",true},{"TeamFilter","teamFilter",false},
	{"Tracers","tracers",false},{"Boxes","boxes",false},{"Skeleton","skeleton",false},{"Offscreen","offscreen",false},{"Highlight","highlight",false},
	{"EntityUseHitbox","entityUseHitbox",false},{"EntityInfo","entityInfo",false},
}
Settings.MAX_TARGET_TEXT=200
function Settings.Normalize(input)
	input=type(input)=="table" and input or {}
	local out={
		Mode=input.Mode=="Advanced" and "Advanced" or "Simple",
		Range=clamp(tonumber(input.Range) or 1000,25,3000),
		Transparency=clamp(tonumber(input.Transparency) or 0.35,0,0.9),
		Color=hex(input.Color,"#749FFF"),
		EntityColor=hex(input.EntityColor,"#FFB454"),
		EntityNames=type(input.EntityNames)=="string" and #input.EntityNames<=Settings.MAX_TARGET_TEXT and input.EntityNames or "",
		EntityMatch=input.EntityMatch=="Contains" and "Contains" or "Exact",
	}
	for _,flag in ipairs(Settings.Flags) do
		local key,default=flag[1],flag[3]
		out[key]=type(input[key])=="boolean" and input[key] or (input[key]==nil and default or false)
	end
	return out
end
-- get(path) -> value. Reads every ESP option from state through one list, so controller and UI cannot disagree on paths.
function Settings.Read(get)
	local raw={
		Mode=get(Settings.BASE..".mode"),Range=get(Settings.BASE..".range"),Transparency=get(Settings.BASE..".transparency"),Color=get(Settings.BASE..".color"),
		EntityColor=get(Settings.BASE..".entityColor"),EntityNames=get(Settings.BASE..".entityNames"),EntityMatch=get(Settings.BASE..".entityMatch"),
	}
	for _,flag in ipairs(Settings.Flags) do raw[flag[1]]=get(Settings.BASE.."."..flag[2]) end
	return Settings.Normalize(raw)
end
-- Old installs saved settings.visual.esp.mode = "Simple"|"Advanced". Under Simple, the advanced overlays never drew, so any
-- advanced toggles left on would suddenly appear in the unified ESP. Returns a { subPath = value } patch to apply once
-- (and the caller clears `mode`), or nil when there is nothing to migrate.
function Settings.MigrateLegacy(mode,get)
	if mode==nil then return nil end
	local patch={mode=false}
	if mode=="Simple" then
		for _,sub in ipairs({"tracers","boxes","skeleton","offscreen","highlight"}) do
			if get(Settings.BASE.."."..sub)==true then patch[sub]=false end
		end
	end
	return patch
end
return Settings
