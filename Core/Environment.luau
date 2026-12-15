-- Core/Environment: what the hub can and cannot know about its surroundings, kept honest.
--
-- Every signal is classified:
--   verified    - read directly from an API or computed from values the hub itself controls; a wrong value would be a bug.
--   heuristic   - an ESTIMATE from indirect evidence. Useful as a hint, never as a fact, and never used to change the
--                 interface automatically.
--   unavailable - the hub has NO way to observe it, so it makes no claim about it.
-- Scene brightness is the one heuristic here: it is estimated from the game's Lighting properties (time of day, brightness,
-- ambient colors). It cannot see rendered pixels, post-processing, fog, or what is behind the interface on screen.
-- The only thing it can lead to is an optional, opt-in HINT (Advice). Nothing is adjusted automatically, so there is nothing to
-- reverse and no way for it to override a theme or a user preference. Pure logic; tested under plain Lua 5.3.
local ctx = ...
local ThemeStore = ctx.Require("Core/ThemeStore")

local Environment = {}

Environment.Signals = {
	{ Id = "reducedMotion", Class = "verified", Title = "System reduced-motion flag", Detail = "Read from the engine when the client exposes it; reported as unknown when it does not." },
	{ Id = "persistence", Class = "verified", Title = "Settings save status", Detail = "Observed: whether the last write succeeded and could be read back." },
	{ Id = "assetApi", Class = "verified", Title = "Asset loading support", Detail = "Whether getcustomasset exists and which asset files were found or missing." },
	{ Id = "themeContrast", Class = "verified", Title = "Theme text contrast", Detail = "Computed from the theme's own colors (WCAG ratio). Says nothing about the scene." },
	{ Id = "effectGuard", Class = "verified", Title = "Effect cost guard", Detail = "Measured step time of the constellation; stops it when too slow." },
	{ Id = "executorApis", Class = "verified", Title = "Executor capabilities", Detail = "Which of loadstring, HTTP, files and setfenv the executor provides (probed once)." },
	{ Id = "sceneBrightness", Class = "heuristic", Title = "Scene brightness (estimate)", Detail = "Guessed from Lighting time of day, brightness and ambient colors. It cannot see the screen." },
	{ Id = "screenPixels", Class = "unavailable", Title = "Pixels behind the interface", Detail = "No API exposes rendered pixels, so contrast against the actual scene cannot be measured." },
	{ Id = "otherGui", Class = "unavailable", Title = "Other interfaces and overlays", Detail = "Other scripts' or the game's GUIs cannot be inspected for overlap." },
	{ Id = "postProcessing", Class = "unavailable", Title = "Blur, bloom, fog and color grading", Detail = "Not observable from the hub, so not reflected in the estimate." },
}

local function clamp(value, low, high)
	if value < low then return low end
	if value > high then return high end
	return value
end

local function number(value)
	return type(value) == "number" and value == value and value > -1e9 and value < 1e9
end

local function luma(color)
	if type(color) ~= "table" or not (number(color.R) and number(color.G) and number(color.B)) then
		return nil
	end
	return 0.2126 * clamp(color.R, 0, 1) + 0.7152 * clamp(color.G, 0, 1) + 0.0722 * clamp(color.B, 0, 1)
end
Environment.Luma = luma

-- input: { ClockTime (0-24), Brightness, Ambient = {R,G,B}, OutdoorAmbient = {R,G,B}, ExposureCompensation }
-- Returns an estimate in 0..1 (0 dark, 1 very bright), or nil when the inputs are unusable. HEURISTIC.
function Environment.EstimateBrightness(input)
	if type(input) ~= "table" or not number(input.ClockTime) or not number(input.Brightness) then
		return nil
	end
	local ambient, outdoor = luma(input.Ambient), luma(input.OutdoorAmbient)
	if not ambient or not outdoor then
		return nil
	end
	local hours = input.ClockTime % 24
	local daylight = clamp(math.sin(math.pi * (hours - 6) / 12), 0, 1)
	local exposure = number(input.ExposureCompensation) and clamp(input.ExposureCompensation, -3, 3) or 0
	local scale = clamp(1 + exposure * 0.15, 0.5, 1.5) * clamp(input.Brightness / 3, 0.3, 1.2)
	return clamp((0.55 * daylight + 0.45 * ((ambient + outdoor) / 2)) * scale, 0, 1)
end

local DARK_ENTER, DARK_LEAVE, BRIGHT_ENTER, BRIGHT_LEAVE = 0.30, 0.35, 0.70, 0.65

-- "dark" | "mid" | "bright" with hysteresis so the hint does not flicker around a threshold. previous is the last bucket.
function Environment.Bucket(estimate, previous)
	if not number(estimate) then
		return previous or "mid"
	end
	if previous == "dark" then
		return estimate > DARK_LEAVE and (estimate >= BRIGHT_ENTER and "bright" or "mid") or "dark"
	elseif previous == "bright" then
		return estimate < BRIGHT_LEAVE and (estimate <= DARK_ENTER and "dark" or "mid") or "bright"
	end
	if estimate <= DARK_ENTER then return "dark" end
	if estimate >= BRIGHT_ENTER then return "bright" end
	return "mid"
end

-- A theme is "light" when its main surface is light (so dark text on light surfaces).
function Environment.IsLightTheme(colors)
	local hex = colors and colors.Surface
	local value = ThemeStore.Luminance(hex)
	return value ~= nil and value > 0.4
end

-- An advisory hint (never an action), only for the opposite-extreme combinations. Returns nil, or { Key, Title, Body }.
function Environment.Advice(bucket, themeIsLight)
	if bucket == "bright" and not themeIsLight then
		return { Key = "bright-dark-theme", Title = "Bright scene (estimated)", Body = "The lighting looks very bright (a guess from Lighting settings, not from the screen). If the interface is hard to read, try the White theme in Settings, or turn off effects." }
	elseif bucket == "dark" and themeIsLight then
		return { Key = "dark-light-theme", Title = "Dark scene (estimated)", Body = "The lighting looks very dark (a guess from Lighting settings, not from the screen). If the light theme is glaring, pick a dark theme in Settings." }
	end
	return nil
end

local CHECKS = {
	{ Label = "Primary text on the main surface", Foreground = "Text", Background = "Surface", Required = 4.5 },
	{ Label = "Primary text on controls", Foreground = "Text", Background = "Surface3", Required = 4.5 },
	{ Label = "Secondary text on panels", Foreground = "Muted", Background = "Surface2", Required = 3 },
	{ Label = "Accent on the main surface", Foreground = "Accent", Background = "Surface", Required = 3 },
}
Environment.ContrastChecks = CHECKS

-- VERIFIED: contrast ratios computed from the theme's own colors. Returns the list of pairs below their recommended ratio.
function Environment.ContrastIssues(colors)
	local issues = {}
	for _, check in ipairs(CHECKS) do
		local ratio = colors and ThemeStore.Contrast(colors[check.Foreground], colors[check.Background])
		if ratio and ratio < check.Required then
			issues[#issues + 1] = { Label = check.Label, Ratio = ratio, Required = check.Required }
		end
	end
	return issues
end

return Environment
