-- Core/ThemeStore: named custom themes stored in the existing `settings` State branch (persisted by Core/Persistence).
-- Pure logic only (no UI, no Roblox instances) so it can be exercised outside the executor.
--
-- State layout (all primitives, keys match Persistence's ^[%w_]+$ rule):
--   settings.ui.theme                 "Red" (built-in) or "custom:<id>"       (existing key, existing meaning)
--   settings.theme.custom.<id>        { V = 1, Name = "...", Base = "Red", Background = "#RRGGBB", BackgroundAnimation = {...} }
-- Built-in themes are never stored here, so they cannot be edited or deleted through this module.
--
-- Return convention: (true, value) on success, (false, message) on a user-correctable failure. Never throws on bad input.
local ThemeStore = {}

local BUILTIN = { "Default", "Red", "Purple", "Gold", "Yellow", "Green", "Pink", "White", "Noir" }
local BUILTIN_SET = {}
for _, name in ipairs(BUILTIN) do
	BUILTIN_SET[name] = true
end

ThemeStore.BuiltIn = BUILTIN
ThemeStore.MaxThemes = 12
ThemeStore.MaxNameLength = 24
ThemeStore.FormatVersion = 1

local CUSTOM_PREFIX = "custom:"
local PATH_CUSTOM = "settings.theme.custom"
local PATH_SELECTED = "settings.ui.theme"
local PATH_EDITOR = "runtime.themeEditor" -- runtime only (never persisted): the open editor and its unsaved draft
local FALLBACK_HEX = "#808080"

-- Editable tokens. Labels describe where the renderers actually use each token.
ThemeStore.Properties = {
	{ Key = "Background", Label = "Window background", Group = "Surfaces" },
	{ Key = "Surface", Label = "Main surface", Group = "Surfaces" },
	{ Key = "Surface2", Label = "Panels, cards and navigation", Group = "Surfaces" },
	{ Key = "Surface3", Label = "Controls and active navigation", Group = "Surfaces" },
	{ Key = "Surface4", Label = "Hover highlight", Group = "Surfaces" },
	{ Key = "Accent", Label = "Accent", Group = "Accent" },
	{ Key = "AccentStrong", Label = "Accent (strong)", Group = "Accent" },
	{ Key = "AccentSoft", Label = "Accent (soft)", Group = "Accent" },
	{ Key = "AccentWash", Label = "Selection highlight", Group = "Accent" },
	{ Key = "Text", Label = "Primary text", Group = "Text" },
	{ Key = "Muted", Label = "Secondary text", Group = "Text" },
	{ Key = "Faint", Label = "Hint text", Group = "Text" },
	{ Key = "Border", Label = "Borders", Group = "Borders" },
	{ Key = "BorderSoft", Label = "Separators", Group = "Borders" },
	{ Key = "Focus", Label = "Focus border", Group = "Borders" },
	{ Key = "Divider", Label = "Divider", Group = "Borders" },
	{ Key = "Success", Label = "Success", Group = "Status" },
	{ Key = "Warning", Label = "Warning", Group = "Status" },
	{ Key = "Danger", Label = "Error", Group = "Status" },
	{ Key = "Info", Label = "Information", Group = "Status" },
}
-- Persisted keys must satisfy Persistence's ^[%w_]+$ contract. Public style labels stay expressive;
-- BackgroundKey() maps them to compact, key-safe table members.
ThemeStore.BackgroundDefaults = {
	Style = "Constellations",
	Constellations = { Density = 10, Speed = 0.018, Opacity = 0.78, LinkDistance = 0.32 },
	SpaceDust = { Density = 72, Speed = 1, Opacity = 0.78 },
	StarFall = { Density = 18, SpawnRate = 0.7, Speed = 0.24, Direction = 8, StreakLength = 0.10, Size = 2.4, Opacity = 0.42, Glow = 0.35, Variation = 0.6, Twinkle = 0.6, CometRate = 0.35, Depth = 0.7 },
	Wireframe = { Detail = 1, Amplitude = 0.72, Speed = 0.8, Opacity = 0.82 },
	Topography = { Resolution = 96, Speed = 0.2, ContourDensity = 5, Amplitude = 1.15 },
	Mosaic = { CellScale = 1, Speed = 0.42, Opacity = 0.92, TileLimit = 200 },
	Gloss = { Density = 28, AnimatedCount = 18, Speed = 0.085, Opacity = 0.78, Glow = 0.92, Shape = 1, Mood = 1, Haze = 0.55, Dust = 22 },
}
local BACKGROUND_STYLE_KEYS = {
	Constellations = "Constellations", ["Space Dust"] = "SpaceDust", ["Star Fall"] = "StarFall",
	Wireframe = "Wireframe", Topography = "Topography", Mosaic = "Mosaic", Gloss = "Gloss",
}
local BACKGROUND_KEY_STYLES = {}
for style, key in pairs(BACKGROUND_STYLE_KEYS) do BACKGROUND_KEY_STYLES[key] = style end
function ThemeStore.BackgroundKey(style)
	return BACKGROUND_STYLE_KEYS[style] or BACKGROUND_STYLE_KEYS[style == "Constellation" and "Constellations" or style]
end
local BACKGROUND_RANGES = {
	Constellations = { Density = { 4, 26 }, Speed = { 0, 0.12 }, Opacity = { 0.05, 1 }, LinkDistance = { 0.08, 0.8 } },
	["Space Dust"] = { Density = { 8, 120 }, Speed = { 0.25, 2 }, Opacity = { 0.05, 1 } },
	["Star Fall"] = { Density = { 4, 40 }, SpawnRate = { 0.1, 4 }, Speed = { 0.04, 1.5 }, Direction = { -45, 45 }, StreakLength = { 0.01, 0.4 }, Size = { 1, 6 }, Opacity = { 0.05, 1 }, Glow = { 0, 1 }, Variation = { 0, 1 }, Twinkle = { 0, 1 }, CometRate = { 0, 1 }, Depth = { 0, 1 } },
	Wireframe = { Detail = { 0.5, 1.5 }, Amplitude = { 0.1, 1.5 }, Speed = { 0.05, 1.5 }, Opacity = { 0.05, 1 } },
	Topography = { Resolution = { 64, 192 }, Speed = { 0, 1 }, ContourDensity = { 3, 9 }, Amplitude = { 0.6, 1.8 } },
	Mosaic = { CellScale = { 0.7, 1.5 }, Speed = { 0, 1.2 }, Opacity = { 0.05, 1 }, TileLimit = { 48, 200 } },
	Gloss = { Density = { 8, 32 }, AnimatedCount = { 0, 24 }, Speed = { 0.02, 0.35 }, Opacity = { 0.15, 0.95 }, Glow = { 0.25, 1 }, Shape = { 1, 7 }, Mood = { 1, 7 }, Haze = { 0, 1 }, Dust = { 0, 40 } },
}
-- Choice-style settings are stored as whole-number indexes so persistence stays numeric.
local BACKGROUND_INTEGER_FIELDS = {
	Gloss = { Shape = true, Mood = true, Dust = true },
}
local BACKGROUND_ALIASES = {
	Constellation = "Constellations", Constellations = "Constellations",
	Fireflies = "Space Dust", FlowerBlocks = "Space Dust", SpaceDust = "Space Dust", ["Space Dust"] = "Space Dust",
	Starfall = "Star Fall", StarFall = "Star Fall", ["Star Fall"] = "Star Fall",
	Waves = "Wireframe", RibbonWaves = "Wireframe", Wireframe = "Wireframe",
	GrayScott = "Topography", Topography = "Topography",
	Tiles = "Mosaic", GraphicalWaves = "Mosaic", Mosaic = "Mosaic", Image = "Image", ImageBackground = "Image", Gloss = "Gloss", Bokeh = "Gloss", BokehBackground = "Gloss",
}
local BACKGROUND_SOURCES = {
	Constellations = { "Constellations", "Constellation" },
	SpaceDust = { "SpaceDust", "Space Dust", "Fireflies", "FlowerBlocks" },
	StarFall = { "StarFall", "Star Fall", "Starfall" },
	Wireframe = { "Wireframe", "Waves", "RibbonWaves" },
	Topography = { "Topography", "GrayScott" },
	Mosaic = { "Mosaic", "Tiles", "GraphicalWaves" },
	Gloss = { "Gloss", "Bokeh", "BokehBackground" },
}
local function canonicalBackgroundStyle(value)
	if type(value) ~= "string" then return nil end
	return BACKGROUND_ALIASES[value]
end
function ThemeStore.NormalizeBackground(value)
	local out = {}
	local style = type(value) == "table" and canonicalBackgroundStyle(value.Style) or nil
	out.Style = style or "Constellations"
	for key, defaults in pairs(ThemeStore.BackgroundDefaults) do
		if key ~= "Style" then
			out[key] = {}
			local src = {}
			if type(value) == "table" then
				for _, alias in ipairs(BACKGROUND_SOURCES[key] or { key }) do
					if type(value[alias]) == "table" then src = value[alias]; break end
				end
			end
			local rangeSet = BACKGROUND_RANGES[BACKGROUND_KEY_STYLES[key]]
			for field, default in pairs(defaults) do
				local item = tonumber(src[field])
				local range = rangeSet[field]
				if not item or item ~= item or item == math.huge or item == -math.huge then item = default end
				item = math.min(range[2], math.max(range[1], item))
				if (BACKGROUND_INTEGER_FIELDS[BACKGROUND_KEY_STYLES[key]] or {})[field] then item = math.floor(item + 0.5) end
				out[key][field] = item
			end
		end
	end
	return out
end
function ThemeStore.ValidateBackground(value)
	if type(value) ~= "table" then return false, "Background settings must be a map." end
	if value.Style ~= nil and canonicalBackgroundStyle(value.Style) == nil then return false, "Unknown background style." end
	local allowedSourceKeys = { Style = true }
	for key, aliases in pairs(BACKGROUND_SOURCES) do
		local style = BACKGROUND_KEY_STYLES[key]
		local fields = BACKGROUND_RANGES[style]
		for _, alias in ipairs(aliases) do
			allowedSourceKeys[alias] = true
			local supplied = value[alias]
			if supplied ~= nil then
				if type(supplied) ~= "table" then return false, style .. " settings must be a map." end
				for field, item in pairs(supplied) do
					local range = fields[field]
					if not range then return false, "Unknown " .. style .. " setting: " .. tostring(field) end
					local number = tonumber(item)
					if not number or number ~= number or number == math.huge or number == -math.huge or number < range[1] or number > range[2] then return false, "Invalid " .. style .. " setting " .. field .. "." end
				end
			end
		end
	end
	for key in pairs(value) do if not allowedSourceKeys[key] then return false, "Unknown background setting: " .. tostring(key) end end
	return true
end
ThemeStore.BackgroundRanges = BACKGROUND_RANGES
local PROPERTY_SET = {}
for _, property in ipairs(ThemeStore.Properties) do
	PROPERTY_SET[property.Key] = true
end

-- Built-in palettes are owned by Core/ThemeManager; the Interface injects its Palette function.
local provider = nil
function ThemeStore.UsePalettes(fn)
	provider = type(fn) == "function" and fn or nil
end

local function basePalette(name)
	local palette = provider and provider(BUILTIN_SET[name] and name or "Default") or nil
	return type(palette) == "table" and palette or {}
end

-- ---------------------------------------------------------------- colors

-- Accepts "#RRGGBB", "RRGGBB", "#RGB" (any case, surrounding spaces) and returns "#RRGGBB" or nil.
function ThemeStore.NormalizeHex(value)
	if type(value) ~= "string" then
		return nil
	end
	local body = value:match("^%s*#?(%x+)%s*$")
	if not body then
		return nil
	end
	if #body == 3 then
		body = (body:gsub("(%x)", "%1%1"))
	end
	if #body ~= 6 then
		return nil
	end
	return "#" .. body:upper()
end

local function channel(byte)
	local v = byte / 255
	if v <= 0.03928 then
		return v / 12.92
	end
	return ((v + 0.055) / 1.055) ^ 2.4
end

function ThemeStore.Luminance(hex)
	hex = ThemeStore.NormalizeHex(hex)
	if not hex then
		return nil
	end
	local r = tonumber(hex:sub(2, 3), 16)
	local g = tonumber(hex:sub(4, 5), 16)
	local b = tonumber(hex:sub(6, 7), 16)
	return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
end

-- WCAG contrast ratio (1..21) between two hex colors, or nil when either is invalid.
function ThemeStore.Contrast(a, b)
	local la, lb = ThemeStore.Luminance(a), ThemeStore.Luminance(b)
	if not la or not lb then
		return nil
	end
	if la < lb then
		la, lb = lb, la
	end
	return (la + 0.05) / (lb + 0.05)
end

-- ---------------------------------------------------------------- names and ids

local function validId(id)
	return type(id) == "string" and #id >= 2 and #id <= 24 and id:match("^[%w_]+$") ~= nil
end

function ThemeStore.IsBuiltIn(name)
	return BUILTIN_SET[name] == true
end

-- Trims, collapses whitespace and checks length/characters. Returns (true, clean) or (false, message).
function ThemeStore.CleanName(name)
	if type(name) ~= "string" then
		return false, "Theme name must be text."
	end
	local clean = name:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	if clean == "" then
		return false, "Enter a theme name."
	end
	if #clean > ThemeStore.MaxNameLength then
		return false, "Theme name is too long (maximum " .. ThemeStore.MaxNameLength .. " characters)."
	end
	if clean:find("[^%w _%.%-%(%)']") then
		return false, "Use letters, numbers, spaces and . _ - ( ) ' only."
	end
	return true, clean
end

local function rawRecord(state, id)
	if not validId(id) then
		return nil
	end
	local record = state:Get(PATH_CUSTOM .. "." .. id)
	if type(record) == "table" then
		return record
	end
	return nil
end

local function recordName(record)
	if type(record.Name) == "string" and record.Name ~= "" then
		return record.Name
	end
	return "Untitled"
end

-- Newest-first is not needed; the list is sorted case-insensitively by name, then id, so it is stable across sessions.
function ThemeStore.List(state)
	local out = {}
	local all = state:Get(PATH_CUSTOM)
	if type(all) == "table" then
		for id, record in pairs(all) do
			if validId(id) and type(record) == "table" then
				out[#out + 1] = { Id = id, Name = recordName(record), Base = BUILTIN_SET[record.Base] and record.Base or "Default" }
			end
		end
	end
	table.sort(out, function(a, b)
		local la, lb = a.Name:lower(), b.Name:lower()
		if la ~= lb then
			return la < lb
		end
		return a.Id < b.Id
	end)
	return out
end

function ThemeStore.Count(state)
	return #ThemeStore.List(state)
end

-- Case-insensitive; built-in names are reserved. exceptId lets a theme keep its own name when edited.
function ThemeStore.NameTaken(state, name, exceptId)
	local lowered = tostring(name):lower()
	for _, builtin in ipairs(BUILTIN) do
		if builtin:lower() == lowered then
			return true
		end
	end
	for _, entry in ipairs(ThemeStore.List(state)) do
		if entry.Id ~= exceptId and entry.Name:lower() == lowered then
			return true
		end
	end
	return false
end

function ThemeStore.CheckName(state, name, exceptId)
	local ok, clean = ThemeStore.CleanName(name)
	if not ok then
		return false, clean
	end
	if ThemeStore.NameTaken(state, clean, exceptId) then
		return false, "A theme named \"" .. clean .. "\" already exists. Choose a different name."
	end
	return true, clean
end

-- Test seam: replace to make ids deterministic.
function ThemeStore.GenerateId()
	return string.format("t%x%03x", os.time(), math.random(0, 4095))
end

local function newId(state)
	for _ = 1, 50 do
		local id = ThemeStore.GenerateId()
		if validId(id) and not rawRecord(state, id) then
			return id
		end
	end
	return nil
end

-- ---------------------------------------------------------------- reading

-- Full, validated color map for a saved theme. Missing or invalid values fall back to the theme's base palette
-- (then to Default), so a hand-edited or partial record can never produce a nil color. Second result lists the keys
-- that were present but invalid (used for a visible "repaired" notice).
function ThemeStore.Colors(state, id)
	local record = rawRecord(state, id)
	if not record then
		return nil
	end
	local base = basePalette(record.Base)
	local colors, repaired = {}, {}
	for _, property in ipairs(ThemeStore.Properties) do
		local key = property.Key
		local hex = ThemeStore.NormalizeHex(record[key])
		if not hex then
			if record[key] ~= nil then
				repaired[#repaired + 1] = key
			end
			hex = ThemeStore.NormalizeHex(base[key]) or FALLBACK_HEX
		end
		colors[key] = hex
	end
	return colors, repaired
end

function ThemeStore.Get(state, id)
	local record = rawRecord(state, id)
	if not record then
		return nil
	end
	local colors, repaired = ThemeStore.Colors(state, id)
	return {
		Id = id,
		Name = recordName(record),
		Base = BUILTIN_SET[record.Base] and record.Base or "Default",
		Colors = colors,
		BackgroundAnimation = ThemeStore.NormalizeBackground(record.BackgroundAnimation or (type(record.Background) == "table" and record.Background or nil)),
		Repaired = repaired,
	}
end

local function selectionOf(state)
	local raw = state:Get(PATH_SELECTED)
	if type(raw) == "string" and raw ~= "" then
		return raw
	end
	return "Default"
end

function ThemeStore.SelectedRaw(state)
	return selectionOf(state)
end

function ThemeStore.IsSelected(state, id)
	return selectionOf(state) == CUSTOM_PREFIX .. tostring(id)
end

-- What the Interface applies. Never throws; an unusable selection recovers to Default and says why.
--   { Kind = "builtin"|"custom", Name, Id?, Colors? (custom only), Recovered = bool, Reason?, Repaired? }
function ThemeStore.Resolve(state, log)
	local raw = state:Get(PATH_SELECTED)
	if type(raw) ~= "string" or raw == "" then
		return { Kind = "builtin", Name = "Default", Recovered = false }
	end
	if BUILTIN_SET[raw] then
		return { Kind = "builtin", Name = raw, Recovered = false }
	end
	local id = raw:match("^" .. CUSTOM_PREFIX .. "([%w_]+)$")
	if id then
		local theme = ThemeStore.Get(state, id)
		if theme then
			if #theme.Repaired > 0 and log and log.Warn then
				log:Warn("Theme", "custom theme '%s' had invalid values (%s); using base colors for them", theme.Name, table.concat(theme.Repaired, ", "))
			end
			return { Kind = "custom", Name = theme.Name, Id = id, Colors = theme.Colors, BackgroundAnimation = theme.BackgroundAnimation, Recovered = #theme.Repaired > 0, Reason = #theme.Repaired > 0 and "invalid values repaired" or nil, Repaired = theme.Repaired }
		end
		-- The saved theme is gone (deleted or file edited): fall back and stop pointing at it.
		state:Set(PATH_SELECTED, "Default")
		if log and log.Warn then
			log:Warn("Theme", "selected custom theme '%s' no longer exists; reverted to Default", id)
		end
		return { Kind = "builtin", Name = "Default", Recovered = true, Reason = "selected custom theme is missing" }
	end
	if log and log.Warn then
		log:Warn("Theme", "unknown theme '%s'; using Default", tostring(raw))
	end
	return { Kind = "builtin", Name = "Default", Recovered = true, Reason = "unknown theme name" }
end

function ThemeStore.DisplayName(state)
	local raw = selectionOf(state)
	if BUILTIN_SET[raw] then
		return raw
	end
	local id = raw:match("^" .. CUSTOM_PREFIX .. "([%w_]+)$")
	local record = id and rawRecord(state, id)
	if record then
		return recordName(record)
	end
	return "Default"
end

-- ---------------------------------------------------------------- writing

local function buildRecord(name, baseName, colors)
	local record = { V = ThemeStore.FormatVersion, Name = name, Base = baseName, BackgroundAnimation = ThemeStore.NormalizeBackground(nil) }
	for _, property in ipairs(ThemeStore.Properties) do
		record[property.Key] = ThemeStore.NormalizeHex(colors[property.Key]) or FALLBACK_HEX
	end
	return record
end

-- source: a built-in name, "custom:<id>", or a bare id. Defaults to Default.
local function resolveSource(state, source)
	if type(source) == "string" then
		local id = source:match("^" .. CUSTOM_PREFIX .. "([%w_]+)$") or (validId(source) and not BUILTIN_SET[source] and source or nil)
		if id then
			local record = rawRecord(state, id)
			if record then
				return BUILTIN_SET[record.Base] and record.Base or "Default", ThemeStore.Colors(state, id), ThemeStore.NormalizeBackground(record.BackgroundAnimation or (type(record.Background) == "table" and record.Background or nil))
			end
		end
		if BUILTIN_SET[source] then
			return source, basePalette(source), ThemeStore.NormalizeBackground(nil)
		end
	end
	return "Default", basePalette("Default"), ThemeStore.NormalizeBackground(nil)
end

function ThemeStore.Create(state, name, source)
	local ok, clean = ThemeStore.CheckName(state, name, nil)
	if not ok then
		return false, clean
	end
	if ThemeStore.Count(state) >= ThemeStore.MaxThemes then
		return false, "You can keep up to " .. ThemeStore.MaxThemes .. " custom themes. Delete one first."
	end
	local id = newId(state)
	if not id then
		return false, "Could not allocate a theme id. Try again."
	end
	local baseName, colors, background = resolveSource(state, source)
	local record = buildRecord(clean, baseName, colors)
	record.BackgroundAnimation = ThemeStore.NormalizeBackground(background)
	state:Set(PATH_CUSTOM .. "." .. id, record)
	return true, id
end

-- changes.Colors = { Key = "#hex" }. All-or-nothing: one invalid value rejects the whole change.
function ThemeStore.Save(state, id, changes)
	local record = rawRecord(state, id)
	if not record then
		return false, "That theme no longer exists."
	end
	if type(changes) ~= "table" or (changes.Colors == nil and changes.BackgroundAnimation == nil and changes.Background == nil) then return false, "Nothing to save." end
	local colors = changes.Colors
	if colors ~= nil and type(colors) ~= "table" then return false, "Colors must be a map." end
	local updated = {}
	for key, value in pairs(record) do
		updated[key] = value
	end
	local current = ThemeStore.Colors(state, id)
	for _, property in ipairs(ThemeStore.Properties) do
		updated[property.Key] = current[property.Key]
	end
	for key, value in pairs(colors or {}) do
		if not PROPERTY_SET[key] then
			return false, "Unknown theme property: " .. tostring(key)
		end
		local hex = ThemeStore.NormalizeHex(value)
		if not hex then
			return false, "Invalid color for " .. key .. ": use #RRGGBB."
		end
		updated[key] = hex
	end
	local backgroundChange = changes.BackgroundAnimation
	if backgroundChange == nil and type(changes.Background) == "table" then backgroundChange = changes.Background end
	if backgroundChange ~= nil then
		local valid, reason = ThemeStore.ValidateBackground(backgroundChange)
		if not valid then return false, reason end
		updated.BackgroundAnimation = ThemeStore.NormalizeBackground(backgroundChange)
	end
	updated.V = ThemeStore.FormatVersion
	if not BUILTIN_SET[updated.Base] then
		updated.Base = "Default"
	end
	state:Set(PATH_CUSTOM .. "." .. id, updated)
	return true
end

function ThemeStore.Rename(state, id, newName)
	local record = rawRecord(state, id)
	if not record then
		return false, "That theme no longer exists."
	end
	local ok, clean = ThemeStore.CheckName(state, newName, id)
	if not ok then
		return false, clean
	end
	if clean == recordName(record) then
		return true, clean
	end
	local updated = {}
	for key, value in pairs(record) do
		updated[key] = value
	end
	updated.Name = clean
	state:Set(PATH_CUSTOM .. "." .. id, updated)
	return true, clean
end

local function copyName(state, name)
	for n = 1, 99 do
		local suffix = n == 1 and " Copy" or (" Copy " .. n)
		local candidate = name:sub(1, ThemeStore.MaxNameLength - #suffix):gsub(" +$", "") .. suffix
		if not ThemeStore.NameTaken(state, candidate, nil) then
			return candidate
		end
	end
	return nil
end

function ThemeStore.Duplicate(state, id)
	local record = rawRecord(state, id)
	if not record then
		return false, "That theme no longer exists."
	end
	if ThemeStore.Count(state) >= ThemeStore.MaxThemes then
		return false, "You can keep up to " .. ThemeStore.MaxThemes .. " custom themes. Delete one first."
	end
	local name = copyName(state, recordName(record))
	if not name then
		return false, "Could not name the copy. Rename the original first."
	end
	return ThemeStore.Create(state, name, CUSTOM_PREFIX .. id)
end

-- Returns (true, wasSelected). Deleting the active theme switches the selection to Default first.
function ThemeStore.Delete(state, id)
	if not rawRecord(state, id) then
		return false, "That theme no longer exists."
	end
	local wasSelected = ThemeStore.IsSelected(state, id)
	if wasSelected then
		state:Set(PATH_SELECTED, "Default")
	end
	state:Set(PATH_CUSTOM .. "." .. id, nil)
	local editor = state:Get(PATH_EDITOR)
	if type(editor) == "table" and editor.Id == id then
		state:Set(PATH_EDITOR, nil)
	end
	return true, wasSelected
end

function ThemeStore.Select(state, selection)
	if BUILTIN_SET[selection] then
		state:Set(PATH_SELECTED, selection)
		return true
	end
	local id = type(selection) == "string" and selection:match("^" .. CUSTOM_PREFIX .. "([%w_]+)$") or nil
	if id and rawRecord(state, id) then
		state:Set(PATH_SELECTED, CUSTOM_PREFIX .. id)
		return true
	end
	return false, "That theme is not available."
end

function ThemeStore.SelectionFor(id)
	return CUSTOM_PREFIX .. id
end

-- ---------------------------------------------------------------- reset scopes

-- Appearance reset: back to the Default theme and delete every saved custom theme. Nothing else is touched.
ThemeStore.AppearanceScope = { "settings.ui.theme", "settings.theme.custom" }
-- Reset All: appearance plus these UI preferences. Keybinds, plugins, webhooks and Admin settings are NOT in scope.
ThemeStore.PreferenceScope = { "settings.ui.scale", "settings.ui.startVisible", "settings.ui.style", "settings.ui.effects", "settings.ui.reduceMotion" }

function ThemeStore.ResetAppearance(state)
	local removed = ThemeStore.Count(state)
	for _, path in ipairs(ThemeStore.AppearanceScope) do
		state:Set(path, nil)
	end
	state:Set(PATH_EDITOR, nil)
	return removed
end

function ThemeStore.ResetAll(state)
	local removed = ThemeStore.ResetAppearance(state)
	for _, path in ipairs(ThemeStore.PreferenceScope) do
		state:Set(path, nil)
	end
	return removed
end

return ThemeStore
