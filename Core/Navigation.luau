-- Core/Navigation: the ONE place that decides which sections appear in navigation, and in what order. Modern, Classic and Mobile
-- all read the result of Navigation.Build instead of each enumerating registry categories themselves.
--
-- Inputs: the section records from Core/Sections (built-in categories are adapted into it by SyncBuiltins; plugin sections are
-- registered by plugins) and the user's saved preferences. Output: an ordered list of entries with a final Visible decision.
--
-- Preferences (settings branch, saved by the existing persistence; deliberately NOT part of "Reset All to Default"):
--   settings.nav.visibility.<key> = { Id = "core.console", Visible = true|false }   explicit user choices only
--   settings.nav.order.<key>      = { Id = "core.visual", Rank = 20 }               explicit user ordering
-- (Records, not id-keyed fields: section ids contain dots, which persistence keys cannot.) Records for sections that are not
-- currently registered (for example a plugin that is not installed) are kept, so they apply again if it returns.
--
-- Rules: Home and Settings are PINNED (always visible, Home first, Settings last, never hideable) so management and recovery
-- controls can never be hidden. Visibility is purely a navigation decision: it never unregisters commands, keybinds, features or
-- security rules. Pure Lua/Luau common subset; tested under plain Lua 5.3.
local ctx = ...
local Sections = ctx.Require("Core/Sections")

local Navigation = {}

local BASE = "settings.nav"
local MAX_RECORDS = 200
Navigation.Base = BASE

-- Recommended defaults, chosen from the real built-in categories: engineering/maintenance pages start hidden and are only
-- exposed in Settings > Tabs & Sections after Advanced visibility controls is enabled. Everything else starts visible.
Navigation.DEFAULT_HIDDEN = {
	["core.misc"] = true,          -- optional miscellaneous tool utilities; available from Settings > Tabs & Sections
	["core.console"] = true,       -- developer console output
	["core.system"] = true,        -- capability diagnostics
	["core.controls_lab"] = true,  -- control test bench
	["core.controls"] = true,      -- control gallery
}

-- Engineering and diagnostic pages are not merely hidden by default: they are gated behind
-- an explicit advanced-mode choice. Turning advanced mode off hides them again without
-- discarding the user's individual visibility choices.
Navigation.ADVANCED_ONLY = {
	["core.console"] = true,
	["core.system"] = true,
	["core.controls_lab"] = true,
	["core.controls"] = true,
}
Navigation.PINNED = Sections.PINNED

function Navigation.IsAdvancedOnly(id)
	return Navigation.ADVANCED_ONLY[id] == true
end

function Navigation.AdvancedMode(state)
	return state:Get(BASE .. ".showAdvanced") == true
end

function Navigation.SetAdvancedMode(state, enabled)
	if type(enabled) ~= "boolean" then return false, "advanced mode must be true or false" end
	state:Set(BASE .. ".showAdvanced", enabled)
	return true
end

-- "Controls Lab" -> "core.controls_lab"
function Navigation.CategoryId(category)
	local slug = tostring(category):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
	if slug == "" then slug = "unnamed" end
	return "core." .. slug
end

function Navigation.DefaultVisible(id)
	return Navigation.DEFAULT_HIDDEN[id] ~= true
end

local function validId(id)
	return type(id) == "string" and #id <= 64 and id:match("^[a-z][a-z0-9_]*%.[a-z0-9_][a-z0-9_%.]*$") ~= nil
end

local function readRecords(state, name, problems, build)
	local raw = state:Get(BASE .. "." .. name)
	local out, seen, dropped, count = {}, {}, 0, 0
	if raw == nil then return out end
	if type(raw) ~= "table" then
		problems[#problems + 1] = name .. " was not a list; ignored"
		return out
	end
	for key, record in pairs(raw) do
		local id, value
		if type(key) == "string" and key:match("^[%w_]+$") and #key <= 24 and type(record) == "table" and validId(record.Id) then
			id, value = record.Id, build(record)
		end
		if id and value ~= nil and not seen[id] and count < MAX_RECORDS then
			seen[id] = true
			count = count + 1
			out[id] = value
		else
			dropped = dropped + 1
		end
	end
	if dropped > 0 then problems[#problems + 1] = name .. ": ignored " .. dropped .. " invalid, duplicate or surplus entr" .. (dropped == 1 and "y" or "ies") end
	return out
end

-- Returns { Visibility = {id -> bool}, Order = {id -> rank}, AdvancedEnabled = bool, Problems = {...} }.
-- Never throws; invalid records are dropped.
function Navigation.Read(state)
	local problems = {}
	return {
		Visibility = readRecords(state, "visibility", problems, function(r) if type(r.Visible) == "boolean" then return r.Visible end return nil end),
		Order = readRecords(state, "order", problems, function(r) if type(r.Rank) == "number" and r.Rank == r.Rank and r.Rank >= 0 and r.Rank <= 1e6 then return r.Rank end return nil end),
		AdvancedEnabled = Navigation.AdvancedMode(state),
		Problems = problems,
	}
end

local function findKey(state, name, id)
	local raw = state:Get(BASE .. "." .. name)
	if type(raw) == "table" then
		for key, record in pairs(raw) do
			if type(record) == "table" and record.Id == id then return key end
		end
	end
	return nil
end

Navigation.GenerateKey = function() return string.format("n%x%03x", os.time(), math.random(0, 4095)) end
local function newKey(state, name)
	for _ = 1, 50 do
		local key = Navigation.GenerateKey()
		if state:Get(BASE .. "." .. name .. "." .. key) == nil then return key end
	end
	return nil
end

local function count(state, name)
	local raw, n = state:Get(BASE .. "." .. name), 0
	if type(raw) == "table" then for _ in pairs(raw) do n = n + 1 end end
	return n
end

-- Stores an explicit choice. Choosing the default removes the record, so saved data only ever holds real customisation.
function Navigation.SetVisible(state, id, visible)
	if not validId(id) then return false, "invalid section id" end
	if type(visible) ~= "boolean" then return false, "visibility must be true or false" end
	if Navigation.PINNED[id] and not visible then return false, "this section is always shown so settings and recovery stay reachable" end
	local key = findKey(state, "visibility", id)
	if visible == Navigation.DefaultVisible(id) then
		if key then state:Set(BASE .. ".visibility." .. key, nil) end
		return true
	end
	if not key then
		if count(state, "visibility") >= MAX_RECORDS then return false, "too many saved visibility choices" end
		key = newKey(state, "visibility")
		if not key then return false, "could not allocate a key" end
	end
	state:Set(BASE .. ".visibility." .. key, { Id = id, Visible = visible })
	return true
end

-- Writes ranks 10, 20, 30 ... for the given ids in the given order (replacing any previous explicit order).
function Navigation.SetOrder(state, orderedIds)
	if type(orderedIds) ~= "table" or #orderedIds > MAX_RECORDS then return false, "invalid order" end
	local seen = {}
	for _, id in ipairs(orderedIds) do
		if not validId(id) or seen[id] then return false, "invalid or duplicate section id in order" end
		seen[id] = true
	end
	state:Set(BASE .. ".order", nil)
	for index, id in ipairs(orderedIds) do
		local key = newKey(state, "order")
		if not key then return false, "could not allocate a key" end
		state:Set(BASE .. ".order." .. key, { Id = id, Rank = index * 10 })
	end
	return true
end

-- Moves one section up (-1) or down (+1) within the movable (non-pinned) ids as currently displayed. Returns ok, newOrder.
function Navigation.Move(state, displayedIds, id, delta)
	local movable = {}
	for _, existing in ipairs(displayedIds) do if not Navigation.PINNED[existing] then movable[#movable + 1] = existing end end
	local index
	for position, existing in ipairs(movable) do if existing == id then index = position end end
	if not index then return false, "that section cannot be moved" end
	local target = index + (delta < 0 and -1 or 1)
	if target < 1 or target > #movable then return false, "already at the edge" end
	movable[index], movable[target] = movable[target], movable[index]
	local ok, why = Navigation.SetOrder(state, movable)
	return ok, ok and movable or why
end

function Navigation.RestoreVisibility(state) state:Set(BASE .. ".visibility", nil) end
function Navigation.RestoreOrder(state) state:Set(BASE .. ".order", nil) end
function Navigation.RestoreAll(state) state:Set(BASE, nil) end

-- Keeps the built-in records in step with the categories that currently have visible features (game-specific packs appear only in their place).
-- categories: array of category names from the feature registry. Returns (added, removed).
function Navigation.SyncBuiltins(sections, categories)
	local added, removed = 0, 0
	local wanted = {}
	local function ensure(id, def)
		wanted[id] = true
		if not sections:Get(id) then
			local ok = sections:Register(def, "builtin")
			if ok then sections:Enable(id); added = added + 1 end
		end
	end
	ensure("core.home", { Id = "core.home", Name = "Home", Kind = "home", Description = "Overview and quick access." })
	ensure("core.settings", { Id = "core.settings", Name = "Settings", Kind = "settings", Description = "Appearance, security, tabs and sections, and more." })
	ensure("core.supported_games", { Id = "core.supported_games", Name = "Supported Games", Kind = "category", Category = "Supported Games", Icon = "gamepad", Description = "Browse supported experiences, integration features, compatibility status, and destinations." })
	ensure("core.script_center", { Id = "core.script_center", Name = "Script Center", Kind = "category", Category = "Script Center", Icon = "code", Description = "Browse curated scripts, the organized library, and external script discovery." })
	for _, category in ipairs(categories or {}) do
		local id = Navigation.CategoryId(category)
		local fullName = tostring(category)
		local displayName = fullName == "Survive and Kill the Killers in Area 51" and "SATKIA" or fullName
		ensure(id, { Id = id, Name = displayName, Kind = "category", Category = category, Description = "Built-in " .. fullName .. " features." })
	end
	for _, record in ipairs(sections:List({ Owner = "builtin" })) do
		if not wanted[record.Id] then sections:Unregister(record.Id, "builtin"); removed = removed + 1 end
	end
	return added, removed
end

local function origin(record)
	if record.Owner == "builtin" then return "Built-in" end
	return "Plugin: " .. tostring(record.Owner:match("^plugin:(.+)$") or record.Owner)
end

-- Home is always before everything (even user-ordered sections) and Settings always after; user ranks sit between the two groups.
local GROUP_RANK = { home = -1e9, builtin = 1000, plugin = 5000, settings = 1e9 }

-- records: Sections:List() output. prefs: Navigation.Read. style: "Modern" | "Classic" | "Mobile".
-- Returns { Entries = all entries (for the management panel), Visible = the navigation list, ById = {...} }.
function Navigation.Build(records, prefs, style)
	prefs = prefs or { Visibility = {}, Order = {} }
	local entries, builtinNames, nameCounts = {}, {}, {}
	for _, record in ipairs(records) do
		local kind = record.Def.Kind or (record.Owner == "builtin" and "category" or "plugin")
		local group = kind == "home" and "home" or (kind == "settings" and "settings" or (record.Owner == "builtin" and "builtin" or "plugin"))
		local pinned = Navigation.PINNED[record.Id] == true
		local supported = style == nil or record.Def.Styles[style] == true or record.Owner == "builtin"
		-- Desktop is a large-window layout like Modern and Classic: a plugin section written before it existed (an explicit
		-- Styles list without "Desktop") keeps working there as long as it already supports Modern or Classic.
		if not supported and style == "Desktop" and (record.Def.Styles.Modern == true or record.Def.Styles.Classic == true) then supported = true end
		local available = record.State == "registered" or record.State == "enabled"
		local advancedOnly = Navigation.IsAdvancedOnly(record.Id)
		local wantVisible = prefs.Visibility[record.Id]
		if wantVisible == nil then wantVisible = Navigation.DefaultVisible(record.Id) end
		local hiddenBy
		if pinned then wantVisible = true
		elseif advancedOnly and prefs.AdvancedEnabled ~= true then wantVisible = false; hiddenBy = "advanced"
		elseif not available then hiddenBy = record.State
		elseif not supported then hiddenBy = "style"
		elseif not wantVisible then hiddenBy = (prefs.Visibility[record.Id] ~= nil) and "user" or "default" end
		local entry = {
			Id = record.Id, Name = record.Def.Name, DisplayName = record.Def.DisplayName or record.Def.Name, Kind = kind, Owner = record.Owner, Origin = origin(record), Description = record.Def.Description,
			Category = record.Def.Category, State = record.State, Reason = record.Reason, Pinned = pinned, Supported = supported,
			AdvancedOnly = advancedOnly,
			Visible = (pinned or (available and supported and wantVisible and (not advancedOnly or prefs.AdvancedEnabled == true))) and true or false, HiddenBy = hiddenBy, Group = group,
			Icon = record.Def.Icon, Seq = record.Seq, DefaultOrder = record.Def.Order, Record = record,
		}
		entries[#entries + 1] = entry
		local nameKey = entry.Name:lower()
	nameCounts[nameKey] = (nameCounts[nameKey] or 0) + 1
		if group == "builtin" then builtinNames[#builtinNames + 1] = entry end
	end
	-- Plugin pages share category-page routing in the renderers. Give a colliding name a stable
	-- plugin suffix so built-ins, Home/Settings and other plugins always resolve unambiguously.
	for _, entry in ipairs(entries) do
		if entry.Group == "plugin" and nameCounts[entry.Name:lower()] > 1 then
			entry.Name = entry.Name .. " · " .. entry.Id
			entry.Category = entry.Name
		end
	end
	table.sort(builtinNames, function(a, b) local x, y = a.Name:lower(), b.Name:lower(); if x ~= y then return x < y end return a.Id < b.Id end)
	for index, entry in ipairs(builtinNames) do entry.Rank = GROUP_RANK.builtin + index end -- built-ins keep their established alphabetical order
	for _, entry in ipairs(entries) do
		if entry.Group == "home" then entry.Rank = GROUP_RANK.home
		elseif entry.Group == "settings" then entry.Rank = GROUP_RANK.settings
		elseif entry.Group == "plugin" then entry.Rank = GROUP_RANK.plugin + (entry.DefaultOrder or 5000) + entry.Seq * 0.001 end -- same meaning as Sections:List: explicit Order first, then registration order
		if entry.Id == "core.supported_games" then entry.Rank = GROUP_RANK.home + 1 end -- right after Home so it stays reachable in the Modern dock and Classic sidebar
		if not entry.Pinned and prefs.Order[entry.Id] ~= nil then entry.Rank = prefs.Order[entry.Id] - 1e6 end -- explicit user order wins over defaults
	end
	table.sort(entries, function(a, b) if a.Rank ~= b.Rank then return a.Rank < b.Rank end return a.Id < b.Id end)
	local visible, byId = {}, {}
	for _, entry in ipairs(entries) do
		byId[entry.Id] = entry
		if entry.Visible then visible[#visible + 1] = entry end
	end
	return { Entries = entries, Visible = visible, ById = byId }
end

-- A navigation target (section id) that is no longer visible falls back to Home; nothing stale stays selectable.
function Navigation.Resolve(activeId, built)
	local entry = built.ById[activeId]
	if entry and entry.Visible then return activeId, false end
	return "core.home", true
end

-- Is a built-in feature category currently reachable (visible)? Used to keep hidden pages out of lists and search.
function Navigation.CategoryVisible(built, category)
	local entry = built.ById[Navigation.CategoryId(category)]
	return entry ~= nil and entry.Visible
end

return Navigation
