-- Core/EffectPolicy: pure rules for visual effects (no Roblox APIs, testable under plain Lua 5.3).
--   * which effects are allowed, given the persisted settings and the reduced-motion state
--   * which theme gets a surface-depth gradient and how strong it is
--   * a small performance governor that degrades, then stops, an effect that costs too much per step
--
-- Persisted keys (all booleans, all optional; a missing or non-boolean value means "use the default"):
--   settings.ui.effects.enabled        master switch for every effect below           (default true)
--   settings.ui.effects.constellation  drifting background constellation              (default true)
--   settings.ui.effects.pulse          brief outline pulse when switching tabs        (default true)
--   settings.ui.effects.depth          subtle surface-depth gradient on cards         (default true)
--   settings.ui.reduceMotion           true/false forces reduced motion; unset follows the system setting
-- Persisted string (optional):
--   settings.ui.effects.constellationVariant  "Chemistry" (default: molecules assemble and show formulas),
--                                             "Plain" (drifting web only, no chemistry) or
--                                             "Strong" (no chemistry, denser/longer/brighter web)
local Policy = {}

local BASE = "settings.ui.effects"
Policy.Defaults = { enabled = true, constellation = true, background = "Constellations", pulse = true, depth = true }
Policy.Paths = {
	enabled = BASE .. ".enabled",
	constellation = BASE .. ".constellation",
	pulse = BASE .. ".pulse",
	depth = BASE .. ".depth",
	reduceMotion = "settings.ui.reduceMotion",
	background = BASE .. ".background", -- explicit background choice; missing values resolve to Constellation
	constellationVariant = BASE .. ".constellationVariant", -- Chemistry | Plain | Strong (Constellations style only)
}

-- Constellations style variants. "Chemistry" is the long-standing behaviour and stays the default.
Policy.ConstellationVariants = { "Chemistry", "Plain", "Strong" }
Policy.ConstellationVariantLabels = {
	Chemistry = "With chemistry",
	Plain = "Constellation only",
	Strong = "Strong constellation",
}
Policy.ConstellationVariantDefault = "Chemistry"
local VARIANT_ALIASES = {
	chemistry = "Chemistry", molecules = "Chemistry", default = "Chemistry",
	plain = "Plain", none = "Plain", off = "Plain", constellation = "Plain",
	strong = "Strong", stronger = "Strong",
}
-- Accepts any casing and the legacy aliases above; anything else (nil, numbers, junk) -> nil.
function Policy.NormalizeConstellationVariant(value)
	if type(value) ~= "string" then return nil end
	return VARIANT_ALIASES[string.lower(value)]
end
-- Always returns a valid variant name. state: anything with :Get(path), or nil.
function Policy.ConstellationVariant(state)
	local raw = state and type(state.Get) == "function" and state:Get(Policy.Paths.constellationVariant)
	return Policy.NormalizeConstellationVariant(raw) or Policy.ConstellationVariantDefault
end
Policy.BackgroundStyles = { "Constellations", "Space Dust", "Star Fall", "Wireframe", "Topography", "Mosaic", "Image", "Gloss" }
Policy.BackgroundLabels = {
	Constellations = "Constellations", ["Space Dust"] = "Space Dust", ["Star Fall"] = "Star Fall",
	Wireframe = "Wireframe", Topography = "Topography", Mosaic = "Mosaic", Image = "Image", Gloss = "Gloss",
}

local BACKGROUND_STYLE_SET = {}
for _, name in ipairs(Policy.BackgroundStyles) do BACKGROUND_STYLE_SET[name] = true end
local BACKGROUND_ALIASES = {
	Constellation = "Constellations", Constellations = "Constellations",
	SpaceDust = "Space Dust", Fireflies = "Space Dust", FlowerBlocks = "Space Dust",
	Starfall = "Star Fall", StarFall = "Star Fall", StarfallComet = "Star Fall",
	Waves = "Wireframe", RibbonWaves = "Wireframe", GraphicalWaves = "Mosaic",
	Tiles = "Mosaic", GrayScott = "Topography", ImageBackground = "Image", Bokeh = "Gloss", BokehBackground = "Gloss",
}
function Policy.NormalizeBackgroundStyle(value)
	if type(value) ~= "string" then return nil end
	if BACKGROUND_STYLE_SET[value] then return value end
	return BACKGROUND_ALIASES[value]
end
Policy.DEPTH_STRENGTH = 0.06 -- how much the lower edge of a card is darkened (multiplicative, so it follows any theme color)

local function flag(state, key)
	local value = state:Get(Policy.Paths[key])
	if type(value) == "boolean" then
		return value
	end
	return Policy.Defaults[key]
end

-- state: anything with :Get(path). systemReduced: the engine's reduced-motion flag, or nil when it cannot be read.
-- Returns a plain table; toggles that depend on the master switch are already combined with it.
function Policy.Read(state, systemReduced)
	local master = flag(state, "enabled")
	local override = state:Get(Policy.Paths.reduceMotion)
	local background = Policy.NormalizeBackgroundStyle(state:Get(Policy.Paths.background))
	local reduced, source
	if type(override) == "boolean" then
		reduced, source = override, "setting"
	else
		reduced, source = systemReduced == true, "system"
	end
	return {
		Enabled = master,
		Constellation = master and flag(state, "constellation"), -- legacy key: master background animation toggle
		Background = background, -- nil means the active theme supplies its own style
		Pulse = master and flag(state, "pulse"),
		Depth = master and flag(state, "depth"),
		Reduced = reduced,
		ReducedSource = source,
	}
end

-- "off" | "static" (drawn once, never moves) | "animated"
function Policy.BackgroundMode(policy, name, preview)
	if not policy.Constellation then return "off" end
	-- A preview is deliberately independent of the active global selection.
	-- Outside previews, an explicit saved choice gates the mounted effect. When the key
	-- is absent, the custom theme's BackgroundAnimation.Style remains authoritative.
	if not preview and policy.Background ~= nil and policy.Background ~= name then return "off" end
	if policy.Reduced then return "static" end
	return "animated"
end

-- Backward-compatible mode helper for legacy renderers still mounted by older themes.
function Policy.ConstellationMode(policy)
	if not policy.Constellation then return "off" end
	if policy.Reduced then return "static" end
	return "animated"
end

-- The global selection wins when present; otherwise honour the active theme's style.
function Policy.ResolveBackgroundStyle(state, themeStyle)
	local raw = state and state:Get(Policy.Paths.background)
	local choice = Policy.NormalizeBackgroundStyle(raw)
	if choice then
		return choice, (choice == raw and "setting" or "migrated-setting")
	end
	local themed = Policy.NormalizeBackgroundStyle(themeStyle)
	if themed then return themed, "theme" end
	return "Constellations", "default"
end

function Policy.PulseAllowed(policy)
	return policy.Pulse == true and not policy.Reduced
end

-- themeKind: "builtin" | "custom" (from ThemeStore.Resolve). The built-in Default keeps its established look.
function Policy.DepthStrength(policy, themeKind, themeName)
	if not policy.Depth then
		return 0
	end
	if themeKind == "builtin" and (themeName == "Default" or themeName == nil) then
		return 0
	end
	return Policy.DEPTH_STRENGTH
end

-- ---------------------------------------------------------------- performance governor
-- Feed it the cost (milliseconds) of each effect step. After `window` samples it compares the average to the budget:
--   over budget  -> "degrade" the first time, "stop" the second time; under budget -> "ok" and the level resets down.
-- It only decides; the caller applies the result. Samples are capped, so a single slow frame never triggers anything.
local Governor = {}
Governor.__index = Governor

function Policy.NewGovernor(options)
	options = options or {}
	return setmetatable({
		Budget = options.Budget or 3.0,
		Window = options.Window or 45,
		-- One sample can contribute at most Cap, so a single hitch (garbage collection, a stall) cannot trip the governor.
		Cap = options.Cap or (options.Budget or 3.0) * 4,
		Level = 0,
		_sum = 0,
		_count = 0,
	}, Governor)
end

function Governor:Record(milliseconds)
	local sample = tonumber(milliseconds) or 0
	if sample ~= sample or sample < 0 then
		sample = 0
	end
	self._sum = self._sum + math.min(sample, self.Cap)
	self._count = self._count + 1
	if self._count < self.Window then
		return "ok"
	end
	local average = self._sum / self._count
	self._sum, self._count = 0, 0
	if average > self.Budget then
		self.Level = self.Level + 1
		return self.Level == 1 and "degrade" or "stop"
	end
	if self.Level > 0 then
		self.Level = self.Level - 1
	end
	return "ok"
end

function Governor:Reset()
	self.Level, self._sum, self._count = 0, 0, 0
end

return Policy
