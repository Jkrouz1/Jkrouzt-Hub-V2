local ctx = ...
--[[
	Jkrouzt Interface Selector - Hub-native reimagination, v0.4.3 (non-destructive preview loading, STANDALONE, not wired into the Hub)

	Run as a LocalScript (StarterPlayerScripts) or from an executor.

	Layers (kept separate on purpose):
	  THEME / UI KIT   Hub design tokens + small component helpers that mirror UI/Components.
	  ASSETS           Local PNG resolver (same lookup order as Hub UI/AssetResolver) + preview sources.
	  PREFERENCES      sanitize() + storage adapters (own file by default, optional Hub State adapter).
	  SELECTOR         state, scene (transition controller), view, input wiring.
	  HUB BRIDGE       the only place that talks to the Hub: receives a validated config table.

	Unchanged from v0.3.0: separator-led intro/outro, two-sided focus lighting, preferences,
	dragging, reopening API, watchdogs. See README.md for the audit and the change list.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local ContentProvider = game:GetService("ContentProvider")

local LocalPlayer = Players.LocalPlayer

-- Device detection is shared with Settings and the Desktop style (Core/DeviceProfile). If it cannot be loaded the selector falls
-- back to the same rule inline, so recommending a style can never stop the selector from opening.
local okProfile, DeviceProfile = pcall(function() return ctx.Require("Core/DeviceProfile") end)
if not okProfile or type(DeviceProfile) ~= "table" or type(DeviceProfile.Detect) ~= "function" then
	DeviceProfile = {
		Detect = function(uis)
			local touch, keyboard, mouse = uis and uis.TouchEnabled == true, uis and uis.KeyboardEnabled == true, uis and uis.MouseEnabled == true
			local mobile = touch and not (keyboard and mouse)
			local kind = mobile and "Mobile" or "Desktop"
			return { Kind = kind, Recommended = kind, Reason = mobile and "touchscreen without keyboard and mouse" or "keyboard and mouse detected" }
		end,
		ShouldWarn = function(profile, style) return profile.Kind == "Mobile" and style == "Desktop" end,
		WarnTitle = "Desktop is made for PC",
		WarnBody = "The Desktop style is a large, window-based layout for a keyboard and mouse. On a touchscreen its tabs and buttons are small and harder to tap. Mobile is built for this device.",
	}
end

--==================================================================== CONFIG
local VERSION = "0.4.3"
local GUI_NAME = "JkrouztStyleSelector"
local SAVE_FOLDER = "Jkrouzt"
local SAVE_FILE = SAVE_FOLDER .. "/StyleSelector.json" -- own file: never touches the Hub's settings.json
local STYLE_ORDER = { "Modern", "Classic", "Mobile", "Desktop" }
local OUTRO_WATCHDOG = 6 -- seconds: the Hub never waits longer than this for the outro

-- Optional: Roblox asset ids of the preview PNGs, used only when the local files cannot be resolved.
local PREVIEW_ASSET_IDS = { Modern = nil, Classic = nil, Mobile = nil, Desktop = nil }

local MODE = { Full = 1, Reduced = 0.5, Off = 0 }

--==================================================================== THEME (values copied from the Hub source)
local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end
local WHITE = rgb(255, 255, 255)

-- Components.Theme / Styles/Modern T
local T = {
	Background = rgb(9, 10, 13), Surface = rgb(17, 19, 23), Surface2 = rgb(21, 24, 29),
	Surface3 = rgb(27, 31, 37), Surface4 = rgb(34, 39, 47),
	Border = rgb(66, 72, 84), BorderSoft = rgb(52, 58, 69),
	Text = rgb(243, 245, 249), Muted = rgb(158, 165, 178), Faint = rgb(100, 108, 121),
	Accent = rgb(116, 159, 255), AccentStrong = rgb(95, 139, 240), AccentSoft = rgb(70, 95, 153),
	AccentWash = rgb(34, 45, 69), Success = rgb(104, 216, 150), Warning = rgb(236, 191, 109),
}
-- Components.Radius
local R = { Dock = 17, Surface = 16, Card = 12, Row = 10, Control = 8, Pill = 99 }
-- Components.Font
local FONT = { Regular = Enum.Font.Gotham, Medium = Enum.Font.GothamMedium, Bold = Enum.Font.GothamBold }

-- Modern and Mobile use the default accent; Classic's own token set is slightly more saturated (Styles/Classic T).
local STYLE_ACCENT = {
	Modern = { Accent = T.Accent, Strong = T.AccentStrong, Wash = T.AccentWash },
	Classic = { Accent = rgb(75, 151, 255), Strong = rgb(48, 124, 235), Wash = rgb(30, 54, 84) },
	Mobile = { Accent = T.Accent, Strong = T.AccentStrong, Wash = T.AccentWash },
	Desktop = { Accent = rgb(132, 132, 255), Strong = rgb(108, 108, 240), Wash = rgb(36, 38, 72) }, -- a little more violet than Modern so the tile reads as its own style
}

-- Blurbs are the exact strings of Core/StyleChooser.luau. Preview files: see Assets/Previews.
local STYLE_META = {
	Modern = {
		title = "Modern", blurb = "Floating dock and control center. Smooth and polished.",
		tag = "DOCK  ·  CONTROL CENTER",
		preview = { file = "style-modern.png", alt = { "1000171833.png" }, aspect = 1538 / 1022 },
	},
	Classic = {
		title = "Classic", blurb = "Compact window with a familiar sidebar layout.",
		tag = "SIDEBAR  ·  WINDOW",
		preview = { file = "style-classic.png", alt = { "1000171845.png" }, aspect = 1821 / 864 },
	},
	Mobile = {
		title = "Mobile", blurb = "Touch-first layout with large, easy targets.",
		tag = "TOUCH  ·  LARGE TARGETS",
		preview = { file = "style-mobile.png", alt = { "1000171837.png" }, aspect = 1628 / 864 },
	},
	Desktop = {
		title = "Desktop", blurb = "Browser-style tabs in a large, resizable window.",
		tag = "TABS  ·  LARGE WINDOW",
		preview = { file = "style-desktop.png", alt = {}, aspect = 1600 / 940 },
	},
}

--==================================================================== GEOMETRY
local W, H = 840, 420 -- menu size before UIScale
local ANG0 = 9 -- separator tilt in degrees (top leans right)
local SEP_T = 6 -- separator thickness
local GAP, PAD = 16, 22
local HEADER_H = 48

local function axes(deg)
	local r = math.rad(deg)
	return Vector2.new(math.cos(r), math.sin(r)), Vector2.new(-math.sin(r), math.cos(r)) -- u (across), v (along, down)
end
local CENTER = Vector2.new(W / 2, H / 2)
local HALF = H * math.tan(math.rad(ANG0)) / 2
local LW = math.floor(W / 2 - HALF - SEP_T / 2 - GAP - PAD) -- content width of each side (clear of the tilted separator)
local RX = W - PAD - LW
local SEP_LEN = math.ceil(H / math.cos(math.rad(ANG0))) + 1
local WMAX = math.ceil(W / 2 * math.cos(math.rad(ANG0)) + H / 2 * math.sin(math.rad(ANG0))) + 2
local BIGH = math.ceil(math.sqrt(W * W + H * H)) + 8
local SLIDE = H / 2 + SEP_LEN / 2 + 40
local OVERLAP = SEP_T / 2 - 1 -- panels tuck under the separator: no hairline gap, nothing pokes past it

local function seg(t, a, b) return math.clamp((t - a) / (b - a), 0, 1) end
local function ease(a, s, d) return TweenService:GetValue(a, s, d) end
local LINEAR, OUT, IN, INOUT = Enum.EasingStyle.Linear, Enum.EasingDirection.Out, Enum.EasingDirection.In, Enum.EasingDirection.InOut

--==================================================================== UI KIT (mirrors Components.* conventions)
local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function frame(props, parent)
	props.BorderSizePixel = 0
	if props.BackgroundColor3 == nil then props.BackgroundTransparency = 1 end
	return new("Frame", props, parent)
end
local function label(props, parent)
	props.BackgroundTransparency = 1
	props.BorderSizePixel = 0
	props.Font = props.Font or FONT.Regular
	props.TextColor3 = props.TextColor3 or T.Text
	props.TextSize = props.TextSize or 13
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	props.TextYAlignment = props.TextYAlignment or Enum.TextYAlignment.Center
	return new("TextLabel", props, parent)
end
local function button(props, parent)
	props.AutoButtonColor = false
	props.BorderSizePixel = 0
	props.Text = props.Text or ""
	props.Font = props.Font or FONT.Medium
	props.TextSize = props.TextSize or 12
	return new("TextButton", props, parent)
end
local function corner(o, r) return new("UICorner", { CornerRadius = UDim.new(0, r) }, o) end
local function stroke(o, color, transparency, thickness)
	return new("UIStroke", {
		Color = color or T.Border, Transparency = transparency == nil and 0.68 or transparency,
		Thickness = thickness or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, o)
end
local function box(parent, x, y, w, h, color, radius, transp)
	local f = frame({
		BackgroundColor3 = color, BackgroundTransparency = transp or 0,
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
	}, parent)
	if radius and radius > 0 then corner(f, radius) end
	return f
end
-- line-icon kit: outlined rounded rects + filled bars, recolored with one call (Hub icons are single-tint line art)
local function iconKit(parent, w, h)
	local holder = frame({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(w, h),
	}, parent)
	local strokes, fills = {}, {}
	local kit = {}
	function kit.ring(x, y, w2, h2, radius, thick)
		local f = frame({ Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w2, h2) }, holder)
		corner(f, radius)
		strokes[#strokes + 1] = stroke(f, WHITE, 0, thick or 2)
	end
	function kit.fill(x, y, w2, h2, radius)
		fills[#fills + 1] = box(holder, x, y, w2, h2, WHITE, radius)
	end
	function kit.color(c)
		for _, s in ipairs(strokes) do s.Color = c end
		for _, f in ipairs(fills) do f.BackgroundColor3 = c end
	end
	return kit
end

--==================================================================== ICONS (icon-only selector; one per style)
local ICON_BUILDERS = {}
function ICON_BUILDERS.Modern(parent) -- stacked cards above a floating dock
	local k = iconKit(parent, 38, 36)
	k.fill(3, 1, 32, 7, 3)
	k.fill(3, 11, 32, 8, 3)
	k.ring(1, 23, 36, 11, 5, 2)
	k.fill(8, 27, 4, 4, 2)
	k.fill(17, 27, 4, 4, 2)
	k.fill(26, 27, 4, 4, 2)
	return k.color
end
function ICON_BUILDERS.Classic(parent) -- window with sidebar
	local k = iconKit(parent, 38, 32)
	k.ring(1, 1, 36, 30, 5, 2)
	k.fill(13, 4, 2, 24, 0)
	k.fill(5, 8, 5, 2, 1)
	k.fill(5, 14, 5, 2, 1)
	k.fill(5, 20, 5, 2, 1)
	k.fill(18, 9, 15, 2, 1)
	k.fill(18, 16, 11, 2, 1)
	k.fill(18, 22, 8, 2, 1)
	return k.color
end
function ICON_BUILDERS.Mobile(parent) -- phone with large touch targets
	local k = iconKit(parent, 24, 40)
	k.ring(1, 1, 22, 38, 7, 2)
	k.fill(8, 6, 8, 2, 1)
	k.fill(5, 13, 14, 7, 3)
	k.fill(5, 23, 14, 7, 3)
	k.fill(8, 34, 8, 2, 1)
	return k.color
end

function ICON_BUILDERS.Desktop(parent) -- browser window: tab strip, address bar, page
	local k = iconKit(parent, 40, 32)
	k.ring(1, 1, 38, 30, 5, 2)
	k.fill(5, 5, 11, 4, 2)
	k.fill(18, 5, 8, 4, 2)
	k.fill(28, 5, 7, 4, 2)
	k.fill(5, 13, 30, 4, 2)
	k.fill(5, 20, 13, 7, 2)
	k.fill(21, 20, 14, 7, 2)
	return k.color
end

--==================================================================== ASSETS (same lookup order as Hub UI/AssetResolver)
local Assets = { cache = {} }
local function customAssetFn()
	if typeof(getcustomasset) == "function" then return getcustomasset end
	if typeof(getsynasset) == "function" then return getsynasset end
	return nil
end
-- relativePath is relative to the Assets folder, e.g. "Previews/style-modern.png". Never throws. Returns uri or nil.
function Assets.resolveFile(relativePath)
	local cached = Assets.cache[relativePath]
	if cached ~= nil then return cached or nil end
	local fn = customAssetFn()
	if not fn then return nil end -- not cached: an executor API might appear later
	-- Support both the Hub workspace layout and this standalone package layout.
	-- When the executor's working directory is the parent of StyleSelector/,
	-- the package assets live under "StyleSelector/Assets/". When it is already
	-- inside the package folder, "Assets/" is the correct relative path.
	local candidates = {
		"Jkrouzt/Assets/",
		"Assets/",
		"StyleSelector/Assets/",
		"StyleSelector/",
		"",
	}
	local sawFilesystemAPI = typeof(isfile) == "function"
	local attempted = {}
	for _, base in ipairs(candidates) do
		local path = base .. relativePath
		if not attempted[path] then
			attempted[path] = true
			local exists = true
			if sawFilesystemAPI then
				local ok, res = pcall(isfile, path)
				exists = ok and res == true
			end
			if exists then
				local ok, uri = pcall(fn, path)
				if ok and type(uri) == "string" and uri ~= "" then
					Assets.cache[relativePath] = uri
					return uri
				end
				warn("[JkrouztSelector] Asset resolve failed: " .. path .. " (" .. tostring(uri) .. ")")
			end
		end
	end
	-- Do not cache misses: the executor workspace/API can become available later,
	-- and a later selection/retry should be able to resolve the asset.
	return nil
end
function Assets.previewSource(style, overrides)
	local o = overrides and overrides[style]
	if type(o) == "number" then return "rbxassetid://" .. tostring(o) end
	if type(o) == "string" and o ~= "" then return o end
	local meta = STYLE_META[style].preview
	local uri = Assets.resolveFile("Previews/" .. meta.file)
	if uri then return uri end
	for _, alt in ipairs(meta.alt) do
		uri = Assets.resolveFile("Previews/" .. alt)
		if uri then return uri end
	end
	local id = PREVIEW_ASSET_IDS[style]
	if type(id) == "number" then return "rbxassetid://" .. tostring(id) end
	return nil
end

--==================================================================== PREFERENCES
local function isStyle(s) return type(s) == "string" and table.find(STYLE_ORDER, s) ~= nil end

local Prefs = {}
function Prefs.sanitize(raw)
	raw = type(raw) == "table" and raw or {}
	local anim = raw.anim
	if anim ~= "Full" and anim ~= "Reduced" and anim ~= "Off" then anim = "Full" end
	return {
		style = isStyle(raw.style) and raw.style or nil,
		remember = raw.remember ~= false,
		skip = raw.skip == true,
		anim = anim,
	}
end

-- Default adapter: its own JSON file. load() -> table|nil, save(table) -> boolean
function Prefs.fileAdapter()
	local adapter = {}
	function adapter.load()
		if typeof(isfile) == "function" and typeof(readfile) == "function" then
			local ok, res = pcall(function()
				if isfile(SAVE_FILE) then return HttpService:JSONDecode(readfile(SAVE_FILE)) end
			end)
			if ok and type(res) == "table" then return res end
		end
		if type(_G.__JkrouztSelectorSession) == "table" then return _G.__JkrouztSelectorSession end
		return nil
	end
	function adapter.save(t)
		_G.__JkrouztSelectorSession = t -- session copy is always kept: a failed disk save never loses the choice
		if typeof(writefile) ~= "function" then return false end
		return (pcall(function()
			if typeof(isfolder) == "function" and typeof(makefolder) == "function" and not isfolder(SAVE_FOLDER) then
				makefolder(SAVE_FOLDER)
			end
			writefile(SAVE_FILE, HttpService:JSONEncode(t))
		end))
	end
	return adapter
end

-- Optional adapter for a Hub State object (State:Get/State:Set as used by Core/StyleChooser.luau).
-- Mirrors the chooser's keys: settings.ui.style and settings.ui.skipChooser. NOT used unless opts.state is given.
function Prefs.stateAdapter(state)
	local adapter = {}
	function adapter.load()
		local ok, data = pcall(function()
			local style = state:Get("settings.ui.style")
			local skipFlag = state:Get("settings.ui.skipChooser")
			return {
				style = style,
				skip = isStyle(style) and skipFlag ~= false, -- chooser semantics: nil + saved style stays skipped
				remember = state:Get("settings.ui.selector.remember"),
				anim = state:Get("settings.ui.selector.anim"),
			}
		end)
		return ok and data or nil
	end
	function adapter.save(t)
		return (pcall(function()
			if isStyle(t.style) then
				state:Set("settings.ui.style", t.style)
			else
				state:Set("settings.ui.style", nil)
			end
			state:Set("settings.ui.skipChooser", t.skip == true)
			state:Set("settings.ui.selector.remember", t.remember ~= false)
			state:Set("settings.ui.selector.anim", t.anim)
		end))
	end
	return adapter
end

--==================================================================== HUB BRIDGE (the only Hub-facing surface)
local HubBridge = {}
-- config = { style, remember, skip, anim, source = "selector"|"saved"|"dismissed"|"fallback", confirmed = boolean }
-- Replace during integration; the selector never initializes the Hub itself.
function HubBridge.ApplyConfiguration(config)
	-- The integrated module always supplies opts.onFinished. This no-op remains
	-- only as a defensive standalone fallback and deliberately avoids console output.
	return config
end

local function getGuiParent(opts)
	if opts and typeof(opts.guiParent) == "Instance" then
		return opts.guiParent
	end
	local ok, h = pcall(function() return typeof(gethui) == "function" and gethui() or nil end)
	if ok and h then return h end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local function destroyStale()
	local old = _G.__JkrouztSelectorInstance
	if old and old.destroy then pcall(old.destroy) end
	_G.__JkrouztSelectorInstance = nil
	local parents = { LocalPlayer:FindFirstChild("PlayerGui") }
	pcall(function() if typeof(gethui) == "function" then table.insert(parents, gethui()) end end)
	for _, p in ipairs(parents) do
		local g = p and p:FindFirstChild(GUI_NAME)
		if g then g:Destroy() end
	end
end

--==================================================================== SELECTOR
local API = { Version = VERSION }

function API.Open(opts)
	opts = opts or {}

	----------------------------------------------------------- Phase 0: initialization & safety
	destroyStale() -- duplicate guard: exactly one valid instance
	local adapter = opts.state and Prefs.stateAdapter(opts.state) or Prefs.fileAdapter()
	local saved = adapter.load()
	local prefs = Prefs.sanitize(saved)
	-- Device detection decides which style is preselected and marked as recommended (never forced).
	local device = DeviceProfile.Detect(UserInputService)
	local deviceDefault = device.Recommended
	-- invalid saved style -> Modern; nothing saved at all -> device default
	local startStyle = isStyle(opts.activeStyle) and opts.activeStyle or prefs.style or (saved and "Modern" or deviceDefault)

	local function deliver(cfg)
		local cb = opts.onFinished or HubBridge.ApplyConfiguration
		local ok, err = pcall(cb, cfg)
		if not ok then warn("[JkrouztSelector] Hub apply failed: " .. tostring(err)) end
	end
	local function makeConfig(style, source, confirmed)
		return {
			style = isStyle(style) and style or "Modern",
			remember = prefs.remember, skip = prefs.skip, anim = prefs.anim,
			source = source, confirmed = confirmed == true,
		}
	end

	if prefs.skip and prefs.style and not opts.force then
		deliver(makeConfig(prefs.style, "saved", false)) -- "Do not show again": no UI at all
		return nil
	end

	local function copyAcc(style)
		local a = STYLE_ACCENT[style]
		return { Accent = a.Accent, Strong = a.Strong, Wash = a.Wash }
	end
	local st = {
		dead = false, finished = false, runToken = 0, phase = "init", errors = 0, conns = {},
		interactive = false, canClose = false, locked = false, suppress = false, dragging = false, moved = false,
		style = startStyle, initialStyle = startStyle,
		focus = nil, lightL = 0.5, lightR = 0.5, -- neutral until the intro hands focus to the right side
		acc = copyAcc(startStyle), swap = 1,
		anim = prefs.anim, slideD = prefs.anim == "Full" and 12 or 0,
		scale = 1, center = Vector2.new(0, 0),
	}
	local scene = {
		sepSlide = 1, sepVis = 0, ang = ANG0, sepLen = SEP_LEN,
		wL = 0, wR = 0, hl = 0, frameVis = 0,
		prog = { header = 0, preview = 0, title = 0, icons = 0, prefs = 0, actions = 0 },
	}
	local ui = { sections = {}, layers = {} }
	local animators = {}
	local handle = {}
	local warn = { open = false } -- device notice (Desktop chosen on a touch-only device); show/hide are assigned in build()

	local function connect(sig, fn)
		local c = sig:Connect(fn)
		table.insert(st.conns, c)
		return c
	end
	local function dur(x) return x * (MODE[st.anim] or 1) end

	local function destroyNow()
		if st.dead then return end
		st.dead = true
		for _, c in ipairs(st.conns) do pcall(function() c:Disconnect() end) end
		if ui.gui then pcall(function() ui.gui:Destroy() end) end
		if _G.__JkrouztSelectorInstance == handle then _G.__JkrouztSelectorInstance = nil end
	end
	local function finalize(cfg)
		if st.finished or st.dead then return end
		st.finished = true
		destroyNow() -- Phase 10: clean temporary objects and connections first
		deliver(cfg) -- then hand the validated configuration to the Hub
	end

	-- blocking, cancellable animation step (false if cancelled / destroyed)
	local function step(d, style, dir, fn, token)
		if d <= 0 then
			fn(1)
			return not st.dead and token == st.runToken
		end
		local t0 = os.clock()
		while true do
			if st.dead or token ~= st.runToken then return false end
			local a = math.clamp((os.clock() - t0) / d, 0, 1)
			fn(ease(a, style, dir))
			if a >= 1 then return true end
			RunService.RenderStepped:Wait()
		end
	end
	-- non-blocking keyed animation (a new play on the same key replaces the old one)
	local playTokens = {}
	local function play(key, d, style, dir, fn, done)
		local id = (playTokens[key] or 0) + 1
		playTokens[key] = id
		if d <= 0 then
			fn(1)
			if done then done() end
			return
		end
		task.spawn(function()
			local t0 = os.clock()
			while true do
				if st.dead or playTokens[key] ~= id then return end
				local a = math.clamp((os.clock() - t0) / d, 0, 1)
				fn(ease(a, style, dir))
				if a >= 1 then break end
				RunService.RenderStepped:Wait()
			end
			if done then done() end
		end)
	end

	----------------------------------------------------------- preferences
	local function savePrefs(includeStyle)
		local shouldRememberStyle = prefs.remember or prefs.skip
		local data = {
			remember = prefs.remember,
			skip = prefs.skip,
			anim = prefs.anim,
			style = shouldRememberStyle and prefs.style or nil,
		}
		if includeStyle then
			if shouldRememberStyle and isStyle(st.style) then
				data.style = st.style
				prefs.style = st.style
			else
				-- Remember is disabled and the selector is not suppressed: clear any
				-- stale prior style so Interface falls back to this boot's config.UI.Style.
				data.style = nil
				prefs.style = nil
			end
		end
		if not adapter.save(data) then st.saveFailed = true end -- the session choice survives a failed save
	end
	local function setPref(key, value)
		local cand = { style = prefs.style, remember = prefs.remember, skip = prefs.skip, anim = prefs.anim }
		cand[key] = value
		local clean = Prefs.sanitize(cand) -- validate before saving
		prefs.remember, prefs.skip, prefs.anim = clean.remember, clean.skip, clean.anim
		if key == "anim" then
			st.anim = prefs.anim
			st.slideD = prefs.anim == "Full" and 12 or 0
		end
		savePrefs(false)
	end

	----------------------------------------------------------- focus + selection
	local function setFocus(side) st.focus = side end

	local function applyText(name)
		local meta = STYLE_META[name]
		ui.tagLbl.Text, ui.nameLbl.Text, ui.descLbl.Text = meta.tag, meta.title, meta.blurb
		if ui.recLbl and ui.detLbl then
			local recommended = device.Recommended
			if name == recommended then
				ui.recLbl.Text, ui.recLbl.TextColor3 = "RECOMMENDED FOR THIS DEVICE", T.Success
			elseif DeviceProfile.ShouldWarn(device, name) then
				ui.recLbl.Text, ui.recLbl.TextColor3 = "MADE FOR PC  ·  BETTER HERE: " .. string.upper(recommended), T.Warning
			else
				ui.recLbl.Text, ui.recLbl.TextColor3 = "RECOMMENDED FOR THIS DEVICE: " .. string.upper(recommended), T.Muted
			end
			ui.detLbl.Text = "Detected " .. (device.Kind == "Mobile" and "touch device" or "computer") .. "  ·  " .. tostring(device.Reason or "")
		end
	end
	local function swapText(name)
		play("swap", dur(0.09), Enum.EasingStyle.Sine, IN, function(a)
			st.swap = 1 - a
		end, function()
			applyText(name)
			play("swap", dur(0.2), Enum.EasingStyle.Quad, OUT, function(a) st.swap = a end)
		end)
	end
	local function selectStyle(name)
		if st.locked or st.dead or warn.open then return end
		if not isStyle(name) then return end -- Phase 6: validate the requested style
		setFocus("right")
		if name == st.style then return end
		st.style = name -- indicator, tiles, preview layer and accent all follow this one value
		swapText(name)
	end
	local function cycleStyle(dir)
		local idx = table.find(STYLE_ORDER, st.style) or 1
		selectStyle(STYLE_ORDER[((idx - 1 + dir) % #STYLE_ORDER) + 1])
	end

	----------------------------------------------------------- outro (Phase 9)
	local LEFT_SECTION = { preview = true, title = true }
	local function wipeVisibility(name, ang, w)
		local sec = ui.sections[name]
		local u = axes(ang)
		local sign = LEFT_SECTION[name] and -1 or 1
		local cx, cy = sec.x + sec.w / 2 - W / 2, sec.y + sec.h / 2 - H / 2
		local dist = sign * (cx * u.X + cy * u.Y)
		local r = (sec.w * math.abs(u.X) + sec.h * math.abs(u.Y)) / 2 * 0.7
		local farOk = math.clamp((OVERLAP + w - (dist + r)) / 40 + 1, 0, 1) -- the wipe front has not passed it yet
		local nearOk = math.clamp((dist - r - OVERLAP) / 40 + 1, 0, 1) -- still on its own side of the line
		return math.min(farOk, nearOk)
	end

	local function runOutro(token, quick)
		local k = quick and 0.5 or 1
		local a0, wL0, wR0 = scene.ang, scene.wL, scene.wR
		local p0 = table.clone(scene.prog)
		local hl0, fv0 = scene.hl, scene.frameVis

		-- 1-3: the separator spins to horizontal while both panels wipe inward into it, then they are gone
		if not step(dur(1.15 * k), LINEAR, OUT, function(t)
			local rot = ease(seg(t, 0, 0.82), Enum.EasingStyle.Cubic, INOUT)
			local col = ease(seg(t, 0.12, 1), Enum.EasingStyle.Cubic, INOUT)
			scene.ang = a0 + (90 - a0) * rot
			scene.wL, scene.wR = wL0 * (1 - col), wR0 * (1 - col)
			scene.frameVis = fv0 * (1 - col)
			scene.hl = hl0 * (1 - seg(t, 0.4, 1))
			for name in pairs(ui.sections) do
				if name == "header" then
					scene.prog.header = p0.header * (1 - seg(t, 0, 0.3))
				else
					local w = LEFT_SECTION[name] and scene.wL or scene.wR
					scene.prog[name] = math.min(p0[name], wipeVisibility(name, scene.ang, w))
				end
			end
		end, token) then return false end
		scene.ang, scene.wL, scene.wR = 90, 0, 0

		-- 4-6: the horizontal line stays; both endpoints travel inward to one stationary centre point.
		-- Only the length changes (thickness stays constant), so this is endpoint convergence, not a scale-down.
		if not step(dur(0.95 * k), LINEAR, OUT, function(t)
			scene.sepLen = SEP_LEN + (SEP_T - SEP_LEN) * ease(t, Enum.EasingStyle.Sine, INOUT)
		end, token) then return false end
		scene.sepLen = SEP_T

		-- 7: the final point fades away (fade only, no scaling)
		return step(dur(0.35 * k), Enum.EasingStyle.Sine, OUT, function(a) scene.sepVis = 1 - a end, token)
	end

	local function startOutro(cfg, quick)
		st.runToken += 1 -- cancels any running intro step
		local token = st.runToken
		st.phase = "outro"
		task.delay(OUTRO_WATCHDOG, function() finalize(cfg) end) -- decorative motion can never block the Hub
		task.spawn(function()
			local ok, err = pcall(function()
				if scene.wL < 1 and scene.wR < 1 then
					-- closed while the separator was still entering: just fade the line
					local v0 = scene.sepVis
					step(dur(0.2), Enum.EasingStyle.Sine, OUT, function(a) scene.sepVis = v0 * (1 - a) end, token)
				else
					runOutro(token, quick)
				end
			end)
			if not ok then warn("[JkrouztSelector] outro failed, using safe fallback: " .. tostring(err)) end
			finalize(cfg) -- cancelled, failed or finished: always proceed
		end)
	end

	local function doContinue(skipDeviceNotice)
		if not st.interactive or st.locked or st.dead or warn.open then return end -- only the first Continue counts
		if not isStyle(st.style) then st.style = "Modern" end -- Phase 8: validate
		-- Desktop on a touch-only device: ask before going further. Nothing is locked or saved until the person decides.
		if skipDeviceNotice ~= true and warn.show and DeviceProfile.ShouldWarn(device, st.style) then
			warn.show()
			return
		end
		local clean = Prefs.sanitize({ style = st.style, remember = prefs.remember, skip = prefs.skip, anim = prefs.anim })
		prefs.remember, prefs.skip, prefs.anim = clean.remember, clean.skip, clean.anim
		st.locked, st.interactive = true, false
		savePrefs(true)
		startOutro(makeConfig(st.style, "selector", true), false)
	end
	local function doClose()
		if st.locked or st.dead or not st.canClose then return end
		st.locked, st.interactive = true, false
		startOutro(makeConfig(st.initialStyle, "dismissed", false), true) -- safe dismissal: nothing changes
	end

	----------------------------------------------------------- layout / position
	local function viewport()
		local s = ui.gui and ui.gui.AbsoluteSize or Vector2.new(0, 0)
		if s.X < 10 then
			local cam = workspace.CurrentCamera
			s = cam and cam.ViewportSize or Vector2.new(1280, 720)
		end
		return s
	end
	local function clampCenter(c)
		local vp = viewport()
		local hw, hh, m = W * st.scale / 2, H * st.scale / 2, 6
		return Vector2.new(
			math.clamp(c.X, hw + m, math.max(hw + m, vp.X - hw - m)),
			math.clamp(c.Y, hh + m, math.max(hh + m, vp.Y - hh - m))
		)
	end
	local function relayout()
		local vp = viewport()
		st.scale = math.clamp(math.min((vp.X - 24) / W, (vp.Y - 24) / H), 0.4, 1.1)
		st.center = st.moved and clampCenter(st.center) or vp / 2
	end
	local function resetPosition()
		if st.locked then return end
		st.moved = false
		local from, to = st.center, viewport() / 2
		play("reset", dur(0.35), Enum.EasingStyle.Quart, OUT, function(a) st.center = from:Lerp(to, a) end)
	end

	----------------------------------------------------------- render (single source of truth for the scene)
	local PANEL = {
		LDim = rgb(12, 14, 18), LLit = rgb(23, 27, 34),
		RDim = rgb(14, 16, 21), RLit = rgb(26, 31, 39),
	}
	local function renderScene()
		local ang = scene.ang
		local u, v = axes(ang)
		local wl, wr = math.max(scene.wL, 0), math.max(scene.wR, 0)

		-- panels: rotated slabs whose inner edges hug the separator
		local pl = CENTER - u * (wl / 2 + OVERLAP)
		local pr = CENTER + u * (wr / 2 + OVERLAP)
		ui.bgL.Visible, ui.bgR.Visible = wl > 0.5, wr > 0.5
		ui.bgL.Size, ui.bgR.Size = UDim2.fromOffset(wl, BIGH), UDim2.fromOffset(wr, BIGH)
		ui.bgL.Position, ui.bgR.Position = UDim2.fromOffset(pl.X, pl.Y), UDim2.fromOffset(pr.X, pr.Y)
		ui.bgL.Rotation, ui.bgR.Rotation = ang, ang
		ui.bgL.BackgroundColor3 = PANEL.LDim:Lerp(PANEL.LLit, st.lightL)
		ui.bgR.BackgroundColor3 = PANEL.RDim:Lerp(PANEL.RLit, st.lightR)
		ui.body.Active = (wl > 20 or wr > 20)

		-- separator: the Hub's accent line, brighter on the side that has focus
		local sc = CENTER - v * (SLIDE * scene.sepSlide)
		ui.sep.Visible = scene.sepVis > 0.01
		ui.sep.Position = UDim2.fromOffset(sc.X, sc.Y)
		ui.sep.Rotation = ang
		ui.sep.Size = UDim2.fromOffset(SEP_T, scene.sepLen)
		ui.sep.BackgroundTransparency = 1 - scene.sepVis
		ui.sep.BackgroundColor3 = st.acc.Strong
		local hv = scene.sepVis * scene.hl
		local edge = st.acc.Accent:Lerp(WHITE, 0.45)
		ui.stripL.BackgroundColor3, ui.stripR.BackgroundColor3 = edge, edge
		ui.stripL.BackgroundTransparency = 1 - hv * (0.10 + 0.80 * st.lightL)
		ui.stripR.BackgroundTransparency = 1 - hv * (0.10 + 0.80 * st.lightR)
		ui.glowL.BackgroundColor3, ui.glowR.BackgroundColor3 = st.acc.Accent, st.acc.Accent
		ui.glowL.BackgroundTransparency = 1 - hv * 0.55 * st.lightL
		ui.glowR.BackgroundTransparency = 1 - hv * 0.55 * st.lightR

		-- depth
		local alphas = { 0.30, 0.16, 0.08 }
		for i, s in ipairs(ui.shadows) do s.BackgroundTransparency = 1 - scene.frameVis * alphas[i] end
		ui.outline.Transparency = 1 - 0.55 * scene.frameVis

		-- content sections (CanvasGroups fade as one unit)
		for name, sec in pairs(ui.sections) do
			local p = scene.prog[name]
			local eff = p * ((name == "title") and st.swap or 1)
			sec.cg.GroupTransparency = 1 - eff
			sec.cg.Visible = eff > 0.01
			sec.cg.Position = UDim2.fromOffset(sec.x, sec.y + (1 - p) * st.slideD)
		end
		ui.dragZone.Active = st.canClose and not st.locked

		ui.menu.Position = UDim2.fromOffset(st.center.X, st.center.Y)
		ui.uiScale.Scale = st.scale
	end

	----------------------------------------------------------- intro (Phases 1-4 + focus settle)
	local function forceFinalScene()
		scene.sepSlide, scene.sepVis, scene.ang, scene.sepLen = 0, 1, ANG0, SEP_LEN
		scene.wL, scene.wR, scene.hl, scene.frameVis = WMAX, WMAX, 1, 1
		for key in pairs(scene.prog) do scene.prog[key] = 1 end
		setFocus("right")
	end

	local function runIntro(token)
		st.phase = "intro"
		-- composition: menu hidden, separator above the menu, panels collapsed behind it

		-- the separator enters diagonally, slides to the centre and settles
		if not step(dur(0.8), LINEAR, OUT, function(t)
			scene.sepSlide = 1 - ease(t, Enum.EasingStyle.Quint, OUT)
			scene.sepVis = math.clamp(t * 6, 0, 1)
		end, token) then return false end
		if st.anim == "Full" then
			if not step(0.10, Enum.EasingStyle.Sine, OUT, function(a) scene.sepSlide = -0.012 * a end, token) then return false end
			if not step(0.16, Enum.EasingStyle.Sine, INOUT, function(a) scene.sepSlide = -0.012 * (1 - a) end, token) then return false end
		end
		scene.sepSlide = 0

		-- both panels emerge outward from behind the separator and settle (flat 2D, no perspective)
		st.canClose = true
		if not step(dur(0.75), LINEAR, OUT, function(t)
			local a = ease(t, Enum.EasingStyle.Quart, OUT)
			scene.wL, scene.wR = WMAX * a, WMAX * a
			scene.hl = seg(t, 0.15, 0.6)
			scene.frameVis = seg(t, 0.1, 0.8)
			scene.prog.header = ease(seg(t, 0.5, 1), Enum.EasingStyle.Quad, OUT)
		end, token) then return false end
		scene.wL, scene.wR = WMAX, WMAX

		-- contents appear in a controlled order; focus lighting settles onto the right-hand selector
		setFocus("right")
		if not step(dur(1.0), LINEAR, OUT, function(t)
			local function e(a, b) return ease(seg(t, a, b), Enum.EasingStyle.Quad, OUT) end
			scene.prog.preview = e(0, 0.38)
			scene.prog.title = e(0.18, 0.56)
			scene.prog.icons = e(0.08, 0.46)
			scene.prog.prefs = e(0.34, 0.72)
			scene.prog.actions = e(0.54, 0.92)
		end, token) then return false end

		st.phase = "interactive"
		st.interactive = true
		return true
	end

	----------------------------------------------------------- build the GUI
	local function build()
		local gui = new("ScreenGui", {
			Name = GUI_NAME, ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 10000,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, nil)
		pcall(function() gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
		ui.gui = gui

		-- No fullscreen overlay: the Hub stays visible and clickable around the floating menu.
		ui.menu = frame({ Name = "Menu", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(0, 0) }, gui)
		local root = frame({
			Name = "Root", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(0, 0),
			Size = UDim2.fromOffset(W, H),
		}, ui.menu)
		ui.uiScale = new("UIScale", {}, root)

		ui.shadows = {}
		for i, e in ipairs({ 0, 5, 10 }) do
			local s = frame({
				BackgroundColor3 = rgb(0, 0, 0), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 1,
				Position = UDim2.fromOffset(W / 2 - 4, H / 2 + 6), Size = UDim2.fromOffset(W + e * 2, H + e * 2),
			}, root)
			corner(s, R.Surface + e)
			ui.shadows[i] = s
		end

		-- body: a CanvasGroup so both panels are clipped to one rounded Hub surface
		ui.body = new("CanvasGroup", {
			Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 2,
		}, root)
		corner(ui.body, R.Surface)
		ui.outline = stroke(ui.body, T.Border, 1, 1)

		ui.bgL = frame({
			Name = "PanelLeft", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = PANEL.LDim,
			Size = UDim2.fromOffset(0, BIGH), ZIndex = 1, Visible = false,
		}, ui.body)
		ui.bgR = frame({
			Name = "PanelRight", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = PANEL.RDim,
			Size = UDim2.fromOffset(0, BIGH), ZIndex = 1, Visible = false,
		}, ui.body)

		-- the separator sits above the body; panels tuck under its edges
		ui.sep = frame({
			Name = "Separator", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = T.AccentStrong,
			Size = UDim2.fromOffset(SEP_T, SEP_LEN), ZIndex = 6, Visible = false,
		}, root)
		corner(ui.sep, R.Pill)
		local function sepPart(name, props)
			props.Name = name
			props.BackgroundColor3 = T.Accent
			props.BackgroundTransparency = 1
			props.ZIndex = 5
			return frame(props, ui.sep)
		end
		ui.glowL = sepPart("GlowLeft", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(0, 0), Size = UDim2.new(0, 12, 1, 0) })
		ui.glowR = sepPart("GlowRight", { Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 12, 1, 0) })
		new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.15) }) }, ui.glowL)
		new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) }) }, ui.glowR)
		ui.stripL = sepPart("EdgeLeft", { Size = UDim2.new(0, 2, 1, 0), ZIndex = 7 })
		ui.stripR = sepPart("EdgeRight", { Position = UDim2.new(1, -2, 0, 0), Size = UDim2.new(0, 2, 1, 0), ZIndex = 7 })

		local function section(name, x, y, w, h, z)
			local cg = new("CanvasGroup", {
				Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false,
				Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), ZIndex = z or 3,
			}, ui.body)
			ui.sections[name] = { cg = cg, x = x, y = y, w = w, h = h }
			return cg
		end

		------------------------------------------------- header (brand, drag zone, reset, close)
		ui.dragZone = frame({ Name = "DragZone", Size = UDim2.fromOffset(W, HEADER_H), ZIndex = 3 }, ui.body)
		local hdr = section("header", 0, 0, W, HEADER_H, 4)
		local brand = box(hdr, PAD, 7, 34, 34, T.Surface2, R.Row)
		stroke(brand, T.Border, 0.68, 1)
		local logoText = label({
			Text = "JK", Font = FONT.Bold, TextSize = 14, TextColor3 = T.Accent, Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
		}, brand)
		local logoUri = opts.brandAsset or Assets.resolveFile("Branding/jk-mark.png") -- prefer the Hub asset resolver
		if logoUri then
			new("ImageLabel", {
				Name = "BrandMark", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.47), Size = UDim2.new(1, -8, 1, -8), Image = logoUri,
				ScaleType = Enum.ScaleType.Fit,
			}, brand)
			logoText.Text = ""
		end
		label({ Text = "JKROUZT", Font = FONT.Bold, TextSize = 14, Position = UDim2.fromOffset(PAD + 44, 8), Size = UDim2.fromOffset(180, 16) }, hdr)
		label({ Text = "Interface Selector", TextSize = 11, TextColor3 = T.Muted, Position = UDim2.fromOffset(PAD + 44, 25), Size = UDim2.fromOffset(180, 14) }, hdr)

		ui.closeBtn = button({
			BackgroundColor3 = T.Surface3, Position = UDim2.fromOffset(W - PAD - 32, 8), Size = UDim2.fromOffset(32, 32),
		}, hdr)
		corner(ui.closeBtn, R.Row)
		stroke(ui.closeBtn, T.Border, 0.74, 1)
		for _, rot in ipairs({ 45, -45 }) do
			frame({
				BackgroundColor3 = T.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(14, 2), Rotation = rot,
			}, ui.closeBtn)
		end
		ui.resetBtn = button({
			Text = "Reset", TextColor3 = T.Muted, BackgroundColor3 = T.Surface3,
			Position = UDim2.fromOffset(W - PAD - 32 - 8 - 60, 9), Size = UDim2.fromOffset(60, 30),
		}, hdr)
		corner(ui.resetBtn, R.Control)
		stroke(ui.resetBtn, T.Border, 0.74, 1)
		frame({ BackgroundColor3 = T.BorderSoft, BackgroundTransparency = 0.5, Position = UDim2.fromOffset(0, HEADER_H - 1), Size = UDim2.fromOffset(W, 1) }, hdr)
		local hover = { close = false, reset = false, cont = false }
		for key, b in pairs({ close = ui.closeBtn, reset = ui.resetBtn }) do
			b.MouseEnter:Connect(function() hover[key] = true end)
			b.MouseLeave:Connect(function() hover[key] = false end)
		end
		local hm = { close = 0, reset = 0, cont = 0 }
		table.insert(animators, function(dt)
			local k = 1 - math.exp(-dt * 16)
			hm.close += ((hover.close and 1 or 0) - hm.close) * k
			hm.reset += ((hover.reset and 1 or 0) - hm.reset) * k
			ui.closeBtn.BackgroundColor3 = T.Surface3:Lerp(T.Surface4, hm.close)
			ui.resetBtn.BackgroundColor3 = T.Surface3:Lerp(T.Surface4, hm.reset)
			ui.resetBtn.TextColor3 = T.Muted:Lerp(T.Text, hm.reset)
		end)
		ui.resetBtn.Activated:Connect(function() if not st.suppress then resetPosition() end end)
		ui.closeBtn.Activated:Connect(function() if not st.suppress then doClose() end end)

		------------------------------------------------- LEFT: overview of the selected style (real preview images)
		local pvSec = section("preview", PAD, 58, LW, 214)
		ui.stage = button({
			Name = "Stage", BackgroundColor3 = T.Background, Size = UDim2.fromOffset(LW, 214), ClipsDescendants = true,
		}, pvSec)
		corner(ui.stage, R.Card)
		stroke(ui.stage, T.Border, 0.68, 1)
		ui.stageStrip = frame({ BackgroundColor3 = T.Accent, Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -28, 0, 3), ZIndex = 5 }, ui.stage)
		corner(ui.stageStrip, 2)
		ui.stage.Activated:Connect(function() if st.interactive then setFocus("left") end end)

		local function buildFallback(parent, name)
			local card = frame({ BackgroundColor3 = T.Surface2, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 2 }, parent)
			corner(card, R.Card)
			stroke(card, T.Border, 0.74, 1)
			local iconBox = frame({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, -26), Size = UDim2.fromOffset(60, 60) }, card)
			ICON_BUILDERS[name](iconBox)(T.Muted)
			label({
				Text = STYLE_META[name].title, Font = FONT.Bold, TextSize = 16, Position = UDim2.new(0, 0, 0.5, 14),
				Size = UDim2.new(1, 0, 0, 20), TextXAlignment = Enum.TextXAlignment.Center,
			}, card)
			label({
				Text = "Preview image unavailable", TextSize = 11, TextColor3 = T.Faint, Position = UDim2.new(0, 0, 0.5, 34),
				Size = UDim2.new(1, 0, 0, 14), TextXAlignment = Enum.TextXAlignment.Center,
			}, card)
			return card
		end
		-- one layer per style, built once and cross-faded: image scaled with ScaleType.Fit (aspect ratio preserved,
		-- never cropped or stretched), or a minimal Hub-styled card if the image cannot be resolved or fails to load
		for _, name in ipairs(STYLE_ORDER) do
			local layer = new("CanvasGroup", {
				Name = "Preview_" .. name, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
				Visible = false, GroupTransparency = 1, ZIndex = 2,
			}, ui.stage)
			local fit = frame({ Name = "Fit", Position = UDim2.fromOffset(12, 14), Size = UDim2.new(1, -24, 1, -26) }, layer)
			local info = { group = layer, state = "fallback", source = nil }
			ui.layers[name] = info
			local fallback = buildFallback(fit, name)
			local function showFallback(reason)
				info.state = "fallback"
				info.reason = reason
				fallback.Visible = true
				warn("[JkrouztSelector] " .. name .. " preview fallback: " .. tostring(reason))
			end
			local function loadPreview(uri)
				info.state, info.source = "loading", uri
				local img = new("ImageLabel", {
					Name = "PreviewImage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Image = uri,
					ScaleType = Enum.ScaleType.Fit, ZIndex = 3,
				}, fit)
				-- Never cover or destroy a preview merely because a preload callback
				-- is slow. Roblox may already have rendered the image while PreloadAsync
				-- is still yielding in the background.
				fallback.Visible = false
				local finished = false
				local function finishReady()
					if finished or st.dead then return end
					finished = true
					info.state = "ready"
					info.reason = nil
					fallback.Visible = false
				end
				local function finishFailed(reason)
					if finished or st.dead then return end
					finished = true
					pcall(function() img:Destroy() end)
					showFallback(tostring(reason) .. "; source=" .. tostring(uri))
				end
				-- This watchdog is diagnostic only. It must never destroy the ImageLabel
				-- or replace a preview that Roblox may already have rendered.
				task.delay(20, function()
					if not finished and not st.dead then
						local loadedOk, loaded = pcall(function() return img.IsLoaded end)
						if loadedOk and loaded then
							finishReady()
						else
							warn("[JkrouztSelector] " .. name .. " preload still pending after 20s; keeping image alive. source=" .. tostring(uri))
						end
					end
				end)
				task.spawn(function()
					local callbackStatus = nil
					local callbackSeen = false
					local ok, err = pcall(function()
						ContentProvider:PreloadAsync({ img }, function(_contentId, status)
							callbackStatus = status
							callbackSeen = true
						end)
					end)
					if st.dead or finished then return end
					if not ok then
						warn("[JkrouztSelector] PreloadAsync error for " .. name .. ": " .. tostring(err) .. "; keeping ImageLabel and checking IsLoaded.")
						-- Executor compatibility fallback: continue polling without a
						-- destructive deadline. Only a loaded image marks the preview ready.
						while not st.dead and not finished do
							local good, loaded = pcall(function() return img.IsLoaded end)
							if good and loaded then finishReady() return end
							task.wait(0.25)
						end
						return
					end
					local loadedOk, loaded = pcall(function() return img.IsLoaded end)
					if (callbackSeen and callbackStatus == Enum.AssetFetchStatus.Success) or (loadedOk and loaded) then
						finishReady()
					elseif callbackSeen and callbackStatus == Enum.AssetFetchStatus.Failure then
						finishFailed("ContentProvider reported AssetFetchStatus.Failure")
					else
						-- A missing/unknown callback status is not proof of failure.
						-- Leave the actual image in place and keep checking its load state.
						warn("[JkrouztSelector] " .. name .. " preload returned without a confirmed success/failure; retaining preview.")
						while not st.dead and not finished do
							local good, isLoaded = pcall(function() return img.IsLoaded end)
							if good and isLoaded then finishReady() return end
							task.wait(0.25)
						end
					end
				end)
			end
			local uri = Assets.previewSource(name, opts.previewAssets)
			if uri then
				loadPreview(uri)
			else
				-- Give the executor workspace/filesystem a short opportunity to become
				-- available before declaring the real screenshot unavailable.
				task.spawn(function()
					for attempt = 1, 3 do
						if st.dead then return end
						task.wait(0.75)
						local retryUri = Assets.previewSource(name, opts.previewAssets)
						if retryUri then
							loadPreview(retryUri)
							return
						end
					end
					if not st.dead then
						showFallback("no asset URI resolved after 3 retries; expected Assets/Previews/" .. STYLE_META[name].preview.file)
					end
				end)
			end
		end
		do -- crossfade follows st.style; rapid changes just retarget the mix
			for _, name in ipairs(STYLE_ORDER) do
				local info = ui.layers[name]
				local mix = (name == st.style) and 1 or 0
				table.insert(animators, function(dt)
					local target = (st.style == name) and 1 or 0
					if st.anim == "Off" then mix = target else mix += (target - mix) * (1 - math.exp(-dt * 14)) end
					info.group.Visible = mix > 0.01
					info.group.GroupTransparency = 1 - mix
					info.group.Position = UDim2.fromOffset(0, (1 - mix) * st.slideD)
				end)
			end
		end

		local tSec = section("title", PAD, 284, LW, 122)
		ui.tagLbl = label({ Font = FONT.Bold, TextSize = 10, TextColor3 = T.Accent, Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(LW, 14) }, tSec)
		ui.nameLbl = label({ Font = FONT.Bold, TextSize = 22, Position = UDim2.fromOffset(0, 16), Size = UDim2.fromOffset(LW, 28) }, tSec)
		ui.descLbl = label({
			TextSize = 12, TextColor3 = T.Muted, Position = UDim2.fromOffset(0, 48), Size = UDim2.fromOffset(LW, 36),
			TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		}, tSec)
		ui.recLbl = label({ Font = FONT.Bold, TextSize = 10, Position = UDim2.fromOffset(0, 88), Size = UDim2.fromOffset(LW, 14) }, tSec)
		ui.detLbl = label({ TextSize = 10, TextColor3 = T.Faint, Position = UDim2.fromOffset(0, 104), Size = UDim2.fromOffset(LW, 14) }, tSec)
		applyText(st.style)
		table.insert(animators, function() ui.tagLbl.TextColor3 = st.acc.Accent end)

		------------------------------------------------- RIGHT: icon-only style selector
		local tileGap = 8
		local tileW = math.floor((LW - tileGap * (#STYLE_ORDER - 1)) / #STYLE_ORDER)
		local function tileX(i) return 6 + (i - 1) * (tileW + tileGap) end
		local icSec = section("icons", RX - 6, 56, LW + 12, 98)
		ui.indicator = frame({ Name = "SelectionIndicator", Size = UDim2.fromOffset(tileW + 8, 92), ZIndex = 4 }, icSec)
		corner(ui.indicator, R.Card)
		local indStroke = stroke(ui.indicator, T.Accent, 0.2, 2)
		local indBar = frame({
			BackgroundColor3 = T.AccentStrong, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8),
			Size = UDim2.fromOffset(28, 3),
		}, ui.indicator)
		corner(indBar, 2)
		local indX = tileX(table.find(STYLE_ORDER, st.style)) - 4
		ui.tiles = {}
		for i, name in ipairs(STYLE_ORDER) do
			local tile = button({
				Name = name, BackgroundColor3 = T.Surface3, ZIndex = 2,
				Position = UDim2.fromOffset(tileX(i), 8), Size = UDim2.fromOffset(tileW, 84),
			}, icSec)
			corner(tile, R.Row)
			stroke(tile, T.Border, 0.74, 1)
			local tint = ICON_BUILDERS[name](tile)
			if name == device.Recommended then -- small green dot: the style that fits this device
				local dot = frame({ Name = "RecommendedDot", BackgroundColor3 = T.Success, Position = UDim2.fromOffset(tileW - 16, 8), Size = UDim2.fromOffset(8, 8), ZIndex = 3 }, tile)
				corner(dot, 4)
			end
			local hovered, hmix, smix = false, 0, (name == st.style) and 1 or 0
			tile.MouseEnter:Connect(function() hovered = true end)
			tile.MouseLeave:Connect(function() hovered = false end)
			table.insert(animators, function(dt)
				local k = 1 - math.exp(-dt * 14)
				hmix += ((hovered and 1 or 0) - hmix) * k
				smix += ((st.style == name and 1 or 0) - smix) * k
				tile.BackgroundColor3 = T.Surface3:Lerp(T.Surface4, hmix):Lerp(st.acc.Wash, smix)
				tint(T.Muted:Lerp(T.Text, hmix * 0.6):Lerp(st.acc.Accent, smix))
			end)
			tile.Activated:Connect(function()
				if st.suppress or not st.interactive then return end
				selectStyle(name)
			end)
			ui.tiles[name] = tile
		end
		table.insert(animators, function(dt)
			local target = tileX(table.find(STYLE_ORDER, st.style) or 1) - 4
			indX += (target - indX) * (1 - math.exp(-dt * 16))
			ui.indicator.Position = UDim2.fromOffset(indX, 4)
			indStroke.Color = st.acc.Accent
			indBar.BackgroundColor3 = st.acc.Strong
			ui.stageStrip.BackgroundColor3 = st.acc.Accent
		end)

		------------------------------------------------- RIGHT: preferences (Hub Toggle + Segmented look)
		local prSec = section("prefs", RX, 162, LW, 186)
		local card = frame({ BackgroundColor3 = T.Surface2, Size = UDim2.fromOffset(LW, 89) }, prSec)
		corner(card, R.Card)
		stroke(card, T.Border, 0.68, 1)
		local function addToggleRow(y, title, sub, get, setv)
			local row = button({ BackgroundTransparency = 1, Position = UDim2.fromOffset(0, y), Size = UDim2.fromOffset(LW, 44) }, card)
			label({ Text = title, Font = FONT.Medium, Position = UDim2.fromOffset(14, 6), Size = UDim2.fromOffset(LW - 100, 17) }, row)
			label({ Text = sub, TextSize = 10, TextColor3 = T.Faint, Position = UDim2.fromOffset(14, 23), Size = UDim2.fromOffset(LW - 100, 14) }, row)
			local track = frame({
				BackgroundColor3 = T.Surface, Position = UDim2.fromOffset(LW - 14 - 54, 7), Size = UDim2.fromOffset(54, 30),
			}, row)
			corner(track, R.Pill)
			local trackStroke = stroke(track, T.Border, 0.72, 1)
			local glow = frame({
				BackgroundColor3 = T.Accent, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(1, -6, 1, -6), BackgroundTransparency = 1,
			}, track)
			corner(glow, R.Pill)
			local knob = frame({
				BackgroundColor3 = T.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 15, 0.5, 0),
				Size = UDim2.fromOffset(18, 18), ZIndex = 3,
			}, track)
			corner(knob, R.Pill)
			local mix = get() and 1 or 0
			table.insert(animators, function(dt)
				mix += ((get() and 1 or 0) - mix) * (1 - math.exp(-dt * 18))
				track.BackgroundColor3 = T.Surface:Lerp(st.acc.Strong, mix)
				trackStroke.Color = T.Border:Lerp(st.acc.Accent, mix)
				trackStroke.Transparency = 0.72 - 0.24 * mix
				glow.BackgroundColor3 = st.acc.Accent
				glow.BackgroundTransparency = 1 - 0.28 * mix
				knob.BackgroundColor3 = T.Muted:Lerp(WHITE, mix)
				knob.Position = UDim2.new(0, 15 + 24 * mix, 0.5, 0)
			end)
			row.Activated:Connect(function()
				if not st.interactive or st.suppress then return end
				setFocus("right")
				setv(not get())
			end)
		end
		addToggleRow(0, "Remember selected style", "Keep this choice for next launch", function() return prefs.remember end, function(v) setPref("remember", v) end)
		frame({ BackgroundColor3 = T.BorderSoft, BackgroundTransparency = 0.5, Position = UDim2.fromOffset(0, 44), Size = UDim2.fromOffset(LW, 1) }, card)
		addToggleRow(45, "Do not show again", "Skip this screen on launch", function() return prefs.skip end, function(v) setPref("skip", v) end)

		label({ Text = "ANIMATION", Font = FONT.Bold, TextSize = 10, TextColor3 = T.Muted, Position = UDim2.fromOffset(2, 100), Size = UDim2.fromOffset(LW, 12) }, prSec)
		local segRoot = frame({ BackgroundColor3 = T.Surface, Position = UDim2.fromOffset(0, 116), Size = UDim2.fromOffset(LW, 30) }, prSec)
		corner(segRoot, R.Control)
		stroke(segRoot, T.Border, 0.74, 1)
		local segW = LW / 3
		local segInd = frame({ BackgroundColor3 = T.AccentStrong, Position = UDim2.fromOffset(2, 2), Size = UDim2.fromOffset(segW - 4, 26), ZIndex = 2 }, segRoot)
		corner(segInd, R.Control - 2)
		local animNames = { "Full", "Reduced", "Off" }
		local segTexts = {}
		for i, name in ipairs(animNames) do
			segTexts[i] = button({
				Text = name, Font = FONT.Bold, BackgroundTransparency = 1, ZIndex = 3,
				Position = UDim2.fromOffset((i - 1) * segW, 0), Size = UDim2.fromOffset(segW, 30),
			}, segRoot)
			segTexts[i].Activated:Connect(function()
				if not st.interactive or st.suppress then return end
				setFocus("right")
				setPref("anim", name)
			end)
		end
		local thumbX = (table.find(animNames, st.anim) or 1) - 1
		table.insert(animators, function(dt)
			thumbX += ((table.find(animNames, st.anim) or 1) - 1 - thumbX) * (1 - math.exp(-dt * 16))
			segInd.Position = UDim2.fromOffset(2 + thumbX * segW, 2)
			segInd.BackgroundColor3 = st.acc.Strong
			for i = 1, 3 do
				segTexts[i].TextColor3 = T.Muted:Lerp(WHITE, math.clamp(1 - math.abs(thumbX - (i - 1)), 0, 1))
			end
		end)
		label({
			Text = "You can switch styles any time from Settings.", TextSize = 11, TextColor3 = T.Muted,
			Position = UDim2.fromOffset(2, 158), Size = UDim2.fromOffset(LW, 16),
		}, prSec)

		------------------------------------------------- RIGHT: continue (Hub primary button look)
		local acSec = section("actions", RX, 358, LW, 44)
		local cont = button({
			Text = "Continue", Font = FONT.Bold, TextSize = 14, TextColor3 = WHITE,
			BackgroundColor3 = T.AccentStrong, Size = UDim2.fromOffset(LW, 44),
		}, acSec)
		corner(cont, R.Row)
		local contStroke = stroke(cont, T.Accent, 0.5, 1)
		cont.MouseEnter:Connect(function() hover.cont = true end)
		cont.MouseLeave:Connect(function() hover.cont = false end)
		table.insert(animators, function(dt)
			hm.cont += ((hover.cont and 1 or 0) - hm.cont) * (1 - math.exp(-dt * 16))
			cont.BackgroundColor3 = st.acc.Strong:Lerp(st.acc.Accent, hm.cont)
			contStroke.Color = st.acc.Accent
			cont.BackgroundTransparency = st.locked and 0.55 or 0
			cont.TextTransparency = st.locked and 0.45 or 0
		end)
		cont.Activated:Connect(function()
			if st.suppress then return end
			setFocus("right")
			doContinue()
		end)

		------------------------------------------------- device notice: Desktop chosen on a touch-only device
		local noticeLayer = frame({
			Name = "DeviceNotice", BackgroundColor3 = rgb(0, 0, 0), BackgroundTransparency = 1,
			Size = UDim2.fromOffset(W, H), ZIndex = 20, Visible = false, Active = true,
		}, root)
		corner(noticeLayer, R.Surface)
		local noticeCard = frame({
			Name = "Card", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0),
			BackgroundColor3 = T.Surface2, Size = UDim2.fromOffset(372, 196), ZIndex = 21,
		}, noticeLayer)
		corner(noticeCard, R.Card)
		stroke(noticeCard, T.Warning, 0.45, 1)
		corner(frame({ BackgroundColor3 = T.Warning, Position = UDim2.fromOffset(20, 22), Size = UDim2.fromOffset(3, 18), ZIndex = 22 }, noticeCard), 2)
		label({ Text = DeviceProfile.WarnTitle, Font = FONT.Bold, TextSize = 16, Position = UDim2.fromOffset(32, 20), Size = UDim2.fromOffset(320, 22), ZIndex = 22 }, noticeCard)
		label({
			Text = DeviceProfile.WarnBody, TextSize = 12, TextColor3 = T.Muted, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
			Position = UDim2.fromOffset(20, 54), Size = UDim2.fromOffset(332, 78), ZIndex = 22,
		}, noticeCard)
		local useRecommended = button({
			Text = "Use " .. tostring(device.Recommended), Font = FONT.Bold, TextSize = 13, TextColor3 = WHITE, BackgroundColor3 = T.AccentStrong,
			Position = UDim2.fromOffset(20, 144), Size = UDim2.fromOffset(160, 36), ZIndex = 22,
		}, noticeCard)
		corner(useRecommended, R.Control)
		local keepChoice = button({
			Text = "Continue anyway", Font = FONT.Medium, TextSize = 13, TextColor3 = T.Text, BackgroundColor3 = T.Surface3,
			Position = UDim2.fromOffset(192, 144), Size = UDim2.fromOffset(160, 36), ZIndex = 22,
		}, noticeCard)
		corner(keepChoice, R.Control)
		stroke(keepChoice, T.Border, 0.6, 1)
		useRecommended.MouseEnter:Connect(function() useRecommended.BackgroundColor3 = T.Accent end)
		useRecommended.MouseLeave:Connect(function() useRecommended.BackgroundColor3 = T.AccentStrong end)
		keepChoice.MouseEnter:Connect(function() keepChoice.BackgroundColor3 = T.Surface4 end)
		keepChoice.MouseLeave:Connect(function() keepChoice.BackgroundColor3 = T.Surface3 end)
		function warn.show()
			if warn.open or st.dead then return end
			warn.open = true
			setFocus("right")
			noticeLayer.Visible = true
			noticeLayer.BackgroundTransparency = 1
			noticeCard.Position = UDim2.new(0.5, 0, 0.5, 10)
			TweenService:Create(noticeLayer, TweenInfo.new(dur(0.18), Enum.EasingStyle.Quad, OUT), { BackgroundTransparency = 0.38 }):Play()
			TweenService:Create(noticeCard, TweenInfo.new(dur(0.22), Enum.EasingStyle.Quart, OUT), { Position = UDim2.new(0.5, 0, 0.5, 0) }):Play()
		end
		function warn.hide()
			if not warn.open then return end
			warn.open = false
			noticeLayer.Visible = false
		end
		useRecommended.Activated:Connect(function()
			warn.hide()
			selectStyle(device.Recommended) -- switches the selection; the person still presses Continue
		end)
		keepChoice.Activated:Connect(function()
			warn.hide()
			doContinue(true) -- informed choice: proceed with Desktop
		end)

		gui.Parent = getGuiParent(opts)
	end

	----------------------------------------------------------- build + wire (safe fallback on failure)
	handle.destroy = destroyNow
	handle.close = doClose
	handle.GetState = function()
		local previews = {}
		for name, info in pairs(ui.layers) do previews[name] = { state = info.state, source = info.source } end
		return { phase = st.phase, style = st.style, locked = st.locked, previews = previews, saveFailed = st.saveFailed == true }
	end
	_G.__JkrouztSelectorInstance = handle

	local okBuild, buildErr = pcall(build)
	if not okBuild then
		warn("[JkrouztSelector] init failed, skipping selector: " .. tostring(buildErr))
		st.finished = true
		destroyNow()
		deliver(makeConfig(prefs.style or startStyle, "fallback", false))
		return nil
	end

	-- master loop: smooth lighting/accent/controls, then render. A failing frame never leaves a broken menu behind.
	connect(RunService.RenderStepped, function(dt)
		local ok, err = pcall(function()
			local k = 1 - math.exp(-dt * 10)
			local tl = st.focus == "left" and 1 or (st.focus == "right" and 0 or 0.5)
			st.lightL += (tl - st.lightL) * k
			st.lightR += ((1 - tl) - st.lightR) * k
			local ka, goal = 1 - math.exp(-dt * 8), STYLE_ACCENT[st.style]
			st.acc.Accent = st.acc.Accent:Lerp(goal.Accent, ka)
			st.acc.Strong = st.acc.Strong:Lerp(goal.Strong, ka)
			st.acc.Wash = st.acc.Wash:Lerp(goal.Wash, ka)
			for _, f in ipairs(animators) do f(dt) end
			renderScene()
		end)
		if not ok then
			st.errors += 1
			if st.errors >= 3 then
				warn("[JkrouztSelector] render error, aborting selector: " .. tostring(err))
				finalize(makeConfig(prefs.style or startStyle, "fallback", false))
			end
		end
	end)

	-- hover focus: geometric (which side of the separator the pointer is on), so moving over controls never flickers
	local function sideAt(p)
		local rel = (p - st.center) / st.scale
		if math.abs(rel.X) > W / 2 or math.abs(rel.Y) > H / 2 then return nil end
		local u = axes(ANG0)
		return (rel:Dot(u) < 0) and "left" or "right"
	end

	-- dragging (header only; button activation is suppressed while and shortly after a drag)
	local drag = { active = false, moved = false }
	ui.dragZone.InputBegan:Connect(function(input)
		if not st.canClose or st.locked then return end
		local t = input.UserInputType
		if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then return end
		drag.active, drag.moved, drag.input = true, false, input
		drag.start = Vector2.new(input.Position.X, input.Position.Y)
		drag.origin = st.center
		st.dragging = true
	end)
	connect(UserInputService.InputChanged, function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement and st.interactive and not st.dragging then
			local side = sideAt(UserInputService:GetMouseLocation())
			if side then setFocus(side) end -- leaving the menu keeps the last lit side
		end
		if drag.active and (input.UserInputType == Enum.UserInputType.MouseMovement or input == drag.input) then
			local d = Vector2.new(input.Position.X, input.Position.Y) - drag.start
			if not drag.moved and d.Magnitude > 4 then
				drag.moved = true
				st.suppress = true
			end
			if drag.moved then
				st.center = clampCenter(drag.origin + d)
				st.moved = true
			end
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		if drag.active and (input == drag.input or input.UserInputType == Enum.UserInputType.MouseButton1) then
			drag.active, st.dragging = false, false
			if drag.moved then task.delay(0.15, function() st.suppress = false end) end
		end
	end)

	-- keyboard
	connect(UserInputService.InputBegan, function(input, gp)
		if gp or not st.canClose then return end
		local key = input.KeyCode
		if key == Enum.KeyCode.Escape then
			if warn.open then warn.hide() else doClose() end -- Esc dismisses the device notice first
		elseif warn.open then
			return -- the notice is modal: arrows and Enter do nothing behind it
		elseif st.interactive then
			if key == Enum.KeyCode.Return or key == Enum.KeyCode.KeypadEnter then
				doContinue()
			elseif key == Enum.KeyCode.Left or key == Enum.KeyCode.Up then
				cycleStyle(-1)
			elseif key == Enum.KeyCode.Right or key == Enum.KeyCode.Down then
				cycleStyle(1)
			end
		end
	end)
	connect(GuiService:GetPropertyChangedSignal("SelectedObject"), function()
		local obj = GuiService.SelectedObject
		if not obj then return end
		for name, sec in pairs(ui.sections) do
			if name ~= "header" and obj:IsDescendantOf(sec.cg) then
				setFocus(LEFT_SECTION[name] and "left" or "right")
			end
		end
	end)

	-- resize / safe-area changes, external destruction
	connect(ui.gui:GetPropertyChangedSignal("AbsoluteSize"), relayout)
	connect(ui.gui.AncestryChanged, function()
		if not st.dead and not ui.gui:IsDescendantOf(game) then
			finalize(makeConfig(prefs.style or startStyle, "fallback", false)) -- never leave a dead selector blocking the Hub
		end
	end)
	if typeof(script) == "Instance" then
		connect(script.Destroying, function() finalize(makeConfig(prefs.style or startStyle, "fallback", false)) end)
	end

	relayout()
	st.runToken += 1
	local token = st.runToken
	task.spawn(function()
		local ok, err = pcall(runIntro, token)
		if not ok and not st.dead then
			warn("[JkrouztSelector] intro failed, showing final state: " .. tostring(err))
			forceFinalScene()
			st.canClose, st.interactive, st.phase = true, true, "interactive"
		end
	end)

	return handle
end

function API.Close()
	local h = _G.__JkrouztSelectorInstance
	if h and h.close then h.close() end
end

_G.JkrouztStyleSelector = API


--==================================================================== HUB ENTRY POINT
-- Bootstrap calls Run() before registry activation. The selector itself remains
-- presentation-only; this adapter owns intro synchronization, Hub persistence,
-- asset resolution, and the final style handoff.
local StyleChooser = {}

local function waitForHubIntro()
	if ctx.IntroFinished then
		return ctx.IntroEndReason
	end
	local event = ctx.IntroEndedEvent
	local deadline = os.clock() + 16
	while not ctx.IntroFinished and os.clock() < deadline do
		if event and event.Event then
			local done = false
			local connection = event.Event:Connect(function()
				done = true
			end)
			task.wait(math.max(0.05, math.min(0.25, deadline - os.clock())))
			connection:Disconnect()
			if done then break end
		else
			task.wait(0.05)
		end
	end
	if not ctx.IntroFinished then
		ctx.IntroFinished, ctx.IntroEndReason = true, "timeout"
		if event then pcall(function() event:Fire("timeout") end) end
	end
	return ctx.IntroEndReason
end

local function validHubStyle(value)
	return value == "Modern" or value == "Classic" or value == "Mobile" or value == "Desktop"
end

function StyleChooser.Run(config, state, capabilities, log, alive)
	alive = alive or function() return true end
	config.UI = config.UI or {}
	local configured = validHubStyle(config.UI.Style) and config.UI.Style or "Mobile"

	if config.Intro and config.Intro.Enabled then
		waitForHubIntro()
	end
	if not alive() then return nil end

	local saved = state and state:Get("settings.ui.style")
	local skipFlag = state and state:Get("settings.ui.skipChooser")
	-- Preserve the existing chooser's legacy semantics: an existing saved style
	-- with nil/true skip flag is applied without showing the initial chooser.
	if validHubStyle(saved) and skipFlag ~= false then
		config.UI.Style = saved
		log:Info("StyleChooser", "using saved interface style %s; chooser skipped", saved)
		return saved
	end

	local okParent, parent = capabilities:Get("Rendering"):Invoke("GetGuiParent")
	if not okParent or not parent then
		log:Warn("StyleChooser", "no GUI parent for the selector; using configured style")
		return validHubStyle(saved) and saved or configured
	end

	-- Resolve the style preview images through the Hub's existing asset pipeline.
	-- Missing local assets are left nil so v0.4.3's explicit fallback/diagnostics apply.
	local previewAssets = {}
	local brandAsset = nil
	local previewPaths = {
		Modern = "Previews/style-modern.png",
		Classic = "Previews/style-classic.png",
		Mobile = "Previews/style-mobile.png",
		Desktop = "Previews/style-desktop.png",
	}
	local assetOk, AssetResolver = pcall(ctx.Require, "UI/AssetResolver")
	if assetOk and type(AssetResolver) == "table" and type(AssetResolver.Resolve) == "function" then
		local brandOk, brandUri = pcall(AssetResolver.Resolve, "Branding/jk-mark.png")
		if brandOk and type(brandUri) == "string" and brandUri ~= "" then
			brandAsset = brandUri
		end
		for style, path in pairs(previewPaths) do
			local ok, uri = pcall(AssetResolver.Resolve, path)
			if ok and type(uri) == "string" and uri ~= "" then
				previewAssets[style] = uri
			else
				log:Warn("StyleChooser", "%s preview asset unavailable at %s; selector fallback will be shown", style, path)
			end
		end
	else
		log:Warn("StyleChooser", "Hub asset resolver unavailable; selector will attempt its local asset resolver")
	end

	local finished, result = false, nil
	local function onFinished(selection)
		if type(selection) ~= "table" then
			selection = { style = configured, source = "fallback", confirmed = false }
		end
		result = selection
		finished = true
	end

	local okOpen, handleOrError = pcall(API.Open, {
		state = state,
		activeStyle = validHubStyle(saved) and saved or configured,
		previewAssets = previewAssets,
		brandAsset = brandAsset,
		guiParent = parent,
		force = true, -- skip behavior was handled above using the Hub's established state rules
		onFinished = onFinished,
	})
	if not okOpen then
		log:Warn("StyleChooser", "selector initialization failed; continuing with %s: %s", configured, tostring(handleOrError))
		return validHubStyle(saved) and saved or configured
	end

	local handle = handleOrError
	local choiceDeadline = os.clock() + 45 -- preserve the former chooser's 45-second failsafe
	while not finished and os.clock() < choiceDeadline do
		if not alive() then
			if handle and type(handle.destroy) == "function" then pcall(handle.destroy) end
			return nil
		end
		task.wait(0.05)
	end
	if not finished and alive() then
		log:Warn("StyleChooser", "no confirmation within 45 seconds; closing selector and keeping the preselected style")
		if handle and type(handle.close) == "function" then pcall(handle.close) end
		local outroDeadline = os.clock() + 6.5
		while not finished and alive() and os.clock() < outroDeadline do task.wait(0.05) end
	end
	if not finished then
		if handle and type(handle.destroy) == "function" then pcall(handle.destroy) end
		return alive() and (validHubStyle(saved) and saved or configured) or nil
	end

	local selected = result and result.style
	if not validHubStyle(selected) then selected = configured end
	if result and result.confirmed then
		config.UI.Style = selected
		log:Info("StyleChooser", "style selected: %s (remember: %s, do not show again: %s, animation: %s)",
			selected, tostring(result.remember), tostring(result.skip), tostring(result.anim))
	elseif result and result.source == "dismissed" then
		-- Closing the selector is a dismissal, not a confirmation. Preserve the
		-- previous active style and saved preference.
		selected = validHubStyle(saved) and saved or configured
		config.UI.Style = selected
		log:Info("StyleChooser", "selector dismissed; keeping %s", selected)
	else
		config.UI.Style = selected
		log:Info("StyleChooser", "selector completed with %s (%s)", selected, tostring(result and result.source))
	end
	return selected
end

return StyleChooser
