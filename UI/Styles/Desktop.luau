-- UI/Styles/Desktop: Jkrouzt Desktop, a browser-style workspace for keyboard-and-mouse screens.
--
-- Presentation only. Features, lifecycle, state, sections and plugins keep flowing through Registry/Lifecycle/State/Navigation,
-- exactly like the Modern, Classic and Mobile renderers; nothing in this file changes how any of them behave.
--
-- Layout (one resizable, draggable window):
--   tab strip   brand mark, one tab per opened section (X to close, drag to reorder, middle-click closes), "+" opens a section menu,
--               minimize / maximize / close on the right. The empty part of the strip drags the window; double-click maximizes.
--   toolbar     an address-bar style search box (live search across visible sections) and the Settings button.
--   workspace   the active tab's page. With no tab open the workspace shows Home, so Home is the default screen and not a tab.
--   drawer      Settings opens as a slide-in panel from the right (not a section). It reuses the shared SettingsPanel.
--   status bar  runtime state, active feature count, and the key that shows or hides the hub.
-- Shortcuts while the window is visible: Ctrl+T new tab menu, Ctrl+W close tab, Ctrl+Tab / Ctrl+Shift+Tab switch tab,
-- Ctrl+L focus search, Esc closes the menu or the Settings drawer.
local ctx = ...
local Lifecycle = ctx.Require("Core/Lifecycle")
local Components = ctx.Require("UI/Components")
local HomeDashboard = ctx.Require("UI/HomeDashboard")
local Controls = ctx.Require("UI/Controls")
local NavigationView = ctx.Require("UI/NavigationView")
local PluginPage = ctx.Require("UI/PluginPage")
local SupportedGamesPanel = ctx.Require("UI/SupportedGamesPanel")
local ScriptCenterPanel = ctx.Require("UI/ScriptCenterPanel")
local AssetResolver = ctx.Require("UI/AssetResolver")
local IconRegistry = ctx.Require("UI/IconRegistry")
local SettingsPanel = ctx.Require("UI/SettingsPanel")
local KeybindPanel = ctx.Require("UI/KeybindPanel")
local Constellation = ctx.Require("UI/Constellation")
local Icon = ctx.Require("UI/Icon")
local DeviceProfile = ctx.Require("Core/DeviceProfile")

local Desktop = {}
Desktop.__index = Desktop

-- Same semantic tokens as every other renderer: ThemeManager.Apply rewrites these in place for the selected theme.
local T = {
	Background = Color3.fromRGB(9, 10, 13),
	Surface = Color3.fromRGB(17, 19, 23),
	Surface2 = Color3.fromRGB(21, 24, 29),
	Surface3 = Color3.fromRGB(27, 31, 37),
	Surface4 = Color3.fromRGB(34, 39, 47),
	Border = Color3.fromRGB(66, 72, 84),
	BorderSoft = Color3.fromRGB(52, 58, 69),
	Text = Color3.fromRGB(243, 245, 249),
	Muted = Color3.fromRGB(158, 165, 178),
	Faint = Color3.fromRGB(100, 108, 121),
	Accent = Color3.fromRGB(116, 159, 255),
	AccentStrong = Color3.fromRGB(95, 139, 240),
	AccentSoft = Color3.fromRGB(70, 95, 153),
	AccentWash = Color3.fromRGB(34, 45, 69),
	Success = Color3.fromRGB(104, 216, 150),
	Danger = Color3.fromRGB(238, 113, 118),
	Warning = Color3.fromRGB(236, 191, 109),
	White = Color3.fromRGB(255, 255, 255),
}
Desktop.Theme = T
Desktop.Version = "1.0.0"

local FONT = Components.Font
local R = Components.Radius

-- Geometry, in logical pixels (the whole window sits under one UIScale).
local WINDOW_RADIUS = 12
local STRIP_H, TOOLBAR_H, STATUS_H = 42, 46, 26
local TAB_H, TAB_GAP = 34, 2
local TAB_MIN, TAB_MAX = 64, 210
local PLUS_SIZE = 30
local BRAND_W = 48
local CAPTION_W = 44
local CAPTIONS_TOTAL = CAPTION_W * 3 + 10
local MIN_W, MIN_H = 660, 420
local DRAWER_W = 460
local SCALE_CHOICES = { { Label = "Auto", Value = 0 }, { Label = "90%", Value = 90 }, { Label = "100%", Value = 100 }, { Label = "115%", Value = 115 }, { Label = "130%", Value = 130 } }

local function create(className, props, children)
	return Components.New(className, props, children)
end
local function label(parent, text, size, font, color, position, textSize)
	return Components.Label({ Parent = parent, Text = text, Size = size, Font = font or FONT.Regular, TextColor3 = color or T.Text, Position = position or UDim2.new(), TextSize = textSize or 13 })
end
local function corner(radius) return Components.Corner(radius) end
local function stroke(color, transparency, thickness) return Components.Stroke(color, transparency, thickness) end
local function tween(instance, duration, properties, easing, direction)
	local info = TweenInfo.new(duration, easing or Enum.EasingStyle.Quint, direction or Enum.EasingDirection.Out)
	local animation = game:GetService("TweenService"):Create(instance, info, properties)
	animation:Play()
	return animation
end
local function connect(scope, signal, callback)
	if scope and signal then scope:Connect(signal, callback) end
end
local function iconNameFor(name, category) return IconRegistry.ForFeature(name, category) end
local function iconPath(name, selected) return IconRegistry.Path(name, selected) end

local function normalize(text)
	local value = string.lower(tostring(text or ""))
	value = value:gsub("^%s+", "")
	value = value:gsub("%s+$", "")
	return value
end
local function slugOf(text)
	local value = string.lower(tostring(text or "home"))
	value = value:gsub("[^%w]+", "-")
	value = value:gsub("^%-+", "")
	value = value:gsub("%-+$", "")
	if value == "" then value = "home" end
	return value
end
-- The key a section is opened under: the same target value Modern and Classic use for navigation.
local function keyOf(entry)
	if entry.Kind == "category" or entry.Kind == "plugin" then return entry.Category or entry.Name end
	return entry.Name
end
local function autoScale(screen)
	return math.clamp(math.min(screen.X / 1920, screen.Y / 1080), 0.85, 1.5)
end

-- Small vector glyphs that need no font and no asset file. Each returns { SetColor = fn, Frames = {...} }.
local function drawBar(parent, x, y, w, h, color, radius)
	return create("Frame", { BackgroundColor3 = color, BorderSizePixel = 0, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), Active = false, ZIndex = 5, Parent = parent }, { corner(radius or 1) })
end
local function drawSquare(parent, x, y, size, color, thickness)
	return create("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(size, size), Active = false, ZIndex = 5, Parent = parent }, { corner(2), stroke(color, 0, thickness or 1.5) })
end

function Desktop.new(env)
	local self = setmetatable({}, Desktop)
	Components.Theme = T -- applied at construction so a style switch always uses this renderer's tokens
	local jk, scope = env.Jkrouzt, env.Scope
	local registry = jk.Modules
	local uis = jk.Services and jk.Services.UserInputService
	local function navigationModel() return NavigationView.Build(jk, "Desktop") end
	local rendering = jk.Capabilities:Get("Rendering")
	local okParent, parent = rendering:Invoke("GetGuiParent")
	if not okParent or not parent then return nil, tostring(parent) end

	local profile = DeviceProfile.Detect(uis)
	self._touchOnly = profile.Kind == "Mobile"
	self._scale = 1
	self._destroyed = false
	self._ready = false
	self._hidden = false
	self._minimized = false
	self._motion = 0
	self._active = nil -- key of the active tab; nil means the Home screen
	self._filter = ""
	self._renderSerial = 0

	local guiName = (jk.Config.UI.GuiName or "Jkrouzt") .. "Desktop"
	local gui = create("ScreenGui", { Name = guiName, ResetOnSpawn = false, IgnoreGuiInset = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 100, Enabled = true })
	-- The launcher and notifications live on their own layer so a hidden or minimized window can still be reopened.
	local controlGui = create("ScreenGui", { Name = guiName .. "Control", ResetOnSpawn = false, IgnoreGuiInset = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 101, Enabled = true })
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
		controlGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)

	-- The root is layout-only and never Active, so it can never swallow input meant for the game.
	local root = create("Frame", { Name = "DesktopRoot", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Active = false, Parent = gui })
	local rootScale = create("UIScale", { Scale = 1, Parent = root })
	local shadow = create("Frame", { Name = "WindowShadow", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.6, BorderSizePixel = 0, Active = false, ZIndex = 1, Parent = root }, { corner(WINDOW_RADIUS + 4) })
	local shadowPop = create("UIScale", { Scale = 1, Parent = shadow })
	local window = create("Frame", { Name = "DesktopWindow", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = T.Surface, BorderSizePixel = 0, Active = true, ClipsDescendants = true, ZIndex = 2, Parent = root }, { corner(WINDOW_RADIUS), stroke(T.Border, 0.35, 1) })
	local windowPop = create("UIScale", { Scale = 1, Parent = window })
	local launcherScale

	------------------------------------------------------------------ title strip (tabs live here)
	local strip = create("Frame", { Name = "TitleStrip", Size = UDim2.new(1, 0, 0, STRIP_H), BackgroundColor3 = T.Background, BorderSizePixel = 0, ZIndex = 8, Parent = window }, { corner(WINDOW_RADIUS) })
	create("Frame", { Name = "StripFill", AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, WINDOW_RADIUS), BackgroundColor3 = T.Background, BorderSizePixel = 0, Active = false, ZIndex = 0, Parent = strip })
	local dragRegion = create("TextButton", { Name = "DragRegion", Text = "", AutoButtonColor = false, Active = true, Selectable = false, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), ZIndex = 1, Parent = strip })

	local brand = create("Frame", { Name = "Brand", Position = UDim2.fromOffset(10, 7), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = T.AccentWash, BorderSizePixel = 0, Active = false, ZIndex = 3, Parent = strip }, { corner(8), stroke(T.Accent, 0.5, 1) })
	local brandText = label(brand, "J", UDim2.fromScale(1, 1), FONT.Bold, T.Accent, UDim2.new(), 14)
	brandText.TextXAlignment = Enum.TextXAlignment.Center
	local brandImage = create("ImageLabel", { Name = "BrandImage", BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -6, 1, -6), Image = "", ScaleType = Enum.ScaleType.Fit, ZIndex = 4, Parent = brand })
	if AssetResolver.Apply(brandImage, "Branding/jk-mark.png", 0) then brandText.Visible = false else brandImage.Visible = false end

	-- Tabs sit in a clipped, horizontally scrolling host. Each tab frame is taller than the strip so its lower corners are
	-- clipped away: only the top corners read as rounded and the active tab merges into the toolbar below it.
	local tabsHost = create("ScrollingFrame", { Name = "Tabs", Position = UDim2.fromOffset(BRAND_W, 0), Size = UDim2.fromOffset(600, STRIP_H), BackgroundTransparency = 1, BorderSizePixel = 0, Active = false, ScrollBarThickness = 0, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.X, ClipsDescendants = true, ZIndex = 3, Parent = strip })
	local plusButton = create("TextButton", { Name = "NewTab", Text = "", AutoButtonColor = false, Active = true, Position = UDim2.fromOffset(BRAND_W + 8, (STRIP_H - PLUS_SIZE) / 2 + 2), Size = UDim2.fromOffset(PLUS_SIZE, PLUS_SIZE - 4), BackgroundColor3 = T.Surface3, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 3, Parent = strip }, { corner(8) })
	local plusIcon = Icon.Create(plusButton, { Name = "PlusIcon", Kind = "plus", Size = 14, Color = T.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 6 })

	-- Window caption buttons: minimize, maximize/restore, close.
	local captions = create("Frame", { Name = "Captions", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(CAPTIONS_TOTAL, STRIP_H), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 3, Parent = strip })
	local function captionButton(name, index)
		return create("TextButton", { Name = name, Text = "", AutoButtonColor = false, Active = true, Position = UDim2.fromOffset((index - 1) * CAPTION_W + 2, 7), Size = UDim2.fromOffset(CAPTION_W - 4, 28), BackgroundColor3 = T.Surface3, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 4, Parent = captions }, { corner(7) })
	end
	local minimizeButton, maximizeButton, closeButton = captionButton("Minimize", 1), captionButton("Maximize", 2), captionButton("Close", 3)
	local minimizeBar = drawBar(minimizeButton, (CAPTION_W - 4) / 2 - 5, 14, 10, 2, T.Muted, 1)
	local maximizeBack = drawSquare(maximizeButton, (CAPTION_W - 4) / 2 - 3, 7, 9, T.Muted, 1.5)
	local maximizeFront = drawSquare(maximizeButton, (CAPTION_W - 4) / 2 - 6, 10, 9, T.Muted, 1.5)
	maximizeFront.BackgroundColor3 = T.Background
	maximizeFront.BackgroundTransparency = 1
	maximizeBack.Visible = false
	local closeIcon = Icon.Create(closeButton, { Name = "CloseIcon", Kind = "close", Size = 12, Color = T.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 6 })

	------------------------------------------------------------------ toolbar (address-bar style search + settings)
	local toolbar = create("Frame", { Name = "Toolbar", Position = UDim2.fromOffset(0, STRIP_H), Size = UDim2.new(1, 0, 0, TOOLBAR_H), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, ZIndex = 10, Parent = window })
	create("Frame", { Name = "ToolbarRule", AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = T.BorderSoft, BackgroundTransparency = 0.35, BorderSizePixel = 0, Active = false, ZIndex = 2, Parent = toolbar })
	local omni = create("Frame", { Name = "Omnibox", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 7), Size = UDim2.new(1, -120, 0, 32), BackgroundColor3 = T.Surface, BorderSizePixel = 0, ZIndex = 3, Parent = toolbar }, { corner(16), stroke(T.Border, 0.6, 1), create("UISizeConstraint", { MaxSize = Vector2.new(780, 32) }) })
	local omniIcon = Icon.Create(omni, { Name = "SearchIcon", Kind = "search", Size = 14, Color = T.Faint, Position = UDim2.new(0, 14, 0.5, -7), ZIndex = 6 })
	local search = create("TextBox", { Name = "Search", PlaceholderText = "Search features...", Text = "", ClearTextOnFocus = false, BackgroundTransparency = 1, BorderSizePixel = 0, TextColor3 = T.Text, PlaceholderColor3 = T.Faint, Font = FONT.Regular, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -72, 1, 0), Position = UDim2.fromOffset(38, 0), ZIndex = 5, Parent = omni })
	local locationLabel = label(omni, "jkrouzt://home", UDim2.fromOffset(190, 32), FONT.Medium, T.Faint, UDim2.new(1, -202, 0, 0), 11)
	locationLabel.TextXAlignment = Enum.TextXAlignment.Right
	locationLabel.ZIndex = 5
	local clearSearch = create("TextButton", { Name = "Clear", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(22, 22), BackgroundColor3 = T.Surface3, BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Text = "", Visible = false, ZIndex = 7, Parent = omni }, { corner(11) })
	local clearIcon = Icon.Create(clearSearch, { Name = "ClearIcon", Kind = "close", Size = 10, Color = T.Faint, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 8 })

	local settingsButton = create("TextButton", { Name = "SettingsButton", Text = "", AutoButtonColor = false, Active = true, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 7), Size = UDim2.fromOffset(32, 32), BackgroundColor3 = T.Surface3, BackgroundTransparency = 0.2, BorderSizePixel = 0, ZIndex = 4, Parent = toolbar }, { corner(9), stroke(T.Border, 0.7, 1) })
	local slidersGlyph = {}
	for index, lineY in ipairs({ 10, 16, 22 }) do
		slidersGlyph[#slidersGlyph + 1] = drawBar(settingsButton, 8, lineY, 16, 2, T.Muted, 1)
		local knobX = ({ 17, 8, 14 })[index]
		slidersGlyph[#slidersGlyph + 1] = create("Frame", { BackgroundColor3 = T.Muted, BorderSizePixel = 0, Position = UDim2.fromOffset(knobX, lineY - 2), Size = UDim2.fromOffset(6, 6), Active = false, ZIndex = 6, Parent = settingsButton }, { corner(3) })
	end
	local function paintSliders(color)
		for _, piece in ipairs(slidersGlyph) do piece.BackgroundColor3 = color end
	end

	------------------------------------------------------------------ workspace
	local body = create("Frame", { Name = "Body", Position = UDim2.fromOffset(0, STRIP_H + TOOLBAR_H), Size = UDim2.new(1, 0, 1, -(STRIP_H + TOOLBAR_H + STATUS_H)), BackgroundColor3 = T.Surface, BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 2, Parent = window })
	local panelTexture = create("ImageLabel", { Name = "PanelTexture", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = 0.78, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1, 1), ZIndex = 1, Active = false, Selectable = false, Parent = body })
	AssetResolver.Apply(panelTexture, "UI/Effects/panel-mesh-overlay.png", 0.4)
	pcall(function() Constellation.Mount(body, jk, T, scope, { ZIndex = panelTexture.ZIndex }) end)
	local content = create("ScrollingFrame", { Name = "Content", Position = UDim2.fromOffset(0, 12), Size = UDim2.new(1, 0, 1, -12), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5, ScrollBarImageColor3 = T.Faint, ScrollBarImageTransparency = 0.35, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, ClipsDescendants = true, ZIndex = 6, Parent = body }, {
		create("UIPadding", { PaddingLeft = UDim.new(0, 22), PaddingRight = UDim.new(0, 22), PaddingBottom = UDim.new(0, 8) }),
		create("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
	})

	-- Status bar
	local statusBar = create("Frame", { Name = "StatusBar", AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, STATUS_H), BackgroundColor3 = T.Background, BorderSizePixel = 0, ZIndex = 10, Parent = window }, { corner(WINDOW_RADIUS) })
	create("Frame", { Name = "StatusFill", Size = UDim2.new(1, 0, 0, WINDOW_RADIUS), BackgroundColor3 = T.Background, BorderSizePixel = 0, Active = false, ZIndex = 0, Parent = statusBar })
	create("Frame", { Name = "StatusRule", Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = T.BorderSoft, BackgroundTransparency = 0.45, BorderSizePixel = 0, Active = false, ZIndex = 1, Parent = statusBar })
	create("Frame", { Name = "StatusDot", Position = UDim2.fromOffset(14, 10), Size = UDim2.fromOffset(6, 6), BackgroundColor3 = T.Success, BorderSizePixel = 0, Active = false, ZIndex = 2, Parent = statusBar }, { corner(3) })
	local statusText = label(statusBar, "Ready", UDim2.new(0.5, -30, 1, 0), FONT.Medium, T.Muted, UDim2.fromOffset(28, 0), 10)
	statusText.ZIndex = 2
	local toggleKeyName = tostring((jk.Config.UI and jk.Config.UI.ToggleKey) or "RightShift")
	local statusHint = label(statusBar, toggleKeyName .. " shows or hides the hub   ·   Desktop " .. Desktop.Version, UDim2.new(0.5, -34, 1, 0), FONT.Regular, T.Faint, UDim2.new(0.5, 0, 0, 0), 10)
	statusHint.TextXAlignment = Enum.TextXAlignment.Right
	statusHint.ZIndex = 2

	------------------------------------------------------------------ settings drawer (slides in from the right)
	local scrim = create("TextButton", { Name = "DrawerScrim", Text = "", AutoButtonColor = false, Active = true, Selectable = false, BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 29, Parent = body })
	local drawer = create("Frame", { Name = "SettingsDrawer", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, DRAWER_W + 40, 0, 0), Size = UDim2.new(0, DRAWER_W, 1, 0), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Active = true, ClipsDescendants = true, Visible = false, ZIndex = 30, Parent = body })
	create("Frame", { Name = "DrawerEdge", Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = T.Border, BackgroundTransparency = 0.4, BorderSizePixel = 0, Active = false, ZIndex = 3, Parent = drawer })
	create("Frame", { Name = "DrawerAccent", Position = UDim2.fromOffset(1, 0), Size = UDim2.new(1, -1, 0, 2), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Active = false, ZIndex = 3, Parent = drawer })
	label(drawer, "Settings", UDim2.new(1, -70, 0, 22), FONT.Bold, T.Text, UDim2.fromOffset(18, 12), 15).ZIndex = 3
	label(drawer, "Appearance, security, tabs and more.", UDim2.new(1, -70, 0, 16), FONT.Regular, T.Muted, UDim2.fromOffset(18, 34), 10).ZIndex = 3
	local drawerClose = create("TextButton", { Name = "CloseDrawer", Text = "", AutoButtonColor = false, Active = true, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 14), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = T.Surface3, BorderSizePixel = 0, ZIndex = 4, Parent = drawer }, { corner(8) })
	local drawerCloseIcon = Icon.Create(drawerClose, { Name = "CloseIcon", Kind = "close", Size = 12, Color = T.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 6 })

	-- Window card: UI size and window reset (kept outside the scrolling settings list, which owns its own children).
	local windowCard = create("Frame", { Name = "WindowCard", Position = UDim2.fromOffset(14, 58), Size = UDim2.new(1, -28, 0, 78), BackgroundColor3 = T.Surface3, BorderSizePixel = 0, ZIndex = 3, Parent = drawer }, { corner(R.Card), stroke(T.Border, 0.7, 1) })
	label(windowCard, "WINDOW SIZE", UDim2.new(1, -120, 0, 14), FONT.Bold, T.Faint, UDim2.fromOffset(12, 9), 9).ZIndex = 4
	local scaleButtons = {}
	local function paintScaleButtons()
		local pct = tonumber(jk.State:Get("settings.ui.desktopScale")) or 0
		if pct < 60 then pct = 0 end
		for _, entry in ipairs(scaleButtons) do
			local selected = entry.Value == pct
			entry.Button.BackgroundColor3 = selected and T.AccentWash or T.Surface2
			entry.Button.TextColor3 = selected and T.Accent or T.Muted
		end
	end
	for index, choice in ipairs(SCALE_CHOICES) do
		local button = create("TextButton", { Name = "Scale_" .. choice.Label, Text = choice.Label, Font = FONT.Medium, TextSize = 11, TextColor3 = T.Muted, AutoButtonColor = false, Active = true, BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Position = UDim2.new((index - 1) / #SCALE_CHOICES, (index == 1) and 12 or 3, 0, 30), Size = UDim2.new(1 / #SCALE_CHOICES, (index == 1 or index == #SCALE_CHOICES) and -15 or -6, 0, 30), ZIndex = 4, Parent = windowCard }, { corner(8) })
		scaleButtons[#scaleButtons + 1] = { Button = button, Value = choice.Value }
		button.Activated:Connect(function()
			jk.State:Set("settings.ui.desktopScale", choice.Value) -- 0 means Auto
		end)
	end
	local resetWindow = create("TextButton", { Name = "ResetWindow", Text = "Reset window position and size", Font = FONT.Regular, TextSize = 10, TextColor3 = T.Muted, TextXAlignment = Enum.TextXAlignment.Left, AutoButtonColor = false, Active = true, BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(12, 62), Size = UDim2.new(1, -24, 0, 14), ZIndex = 4, Parent = windowCard })
	local drawerScroll = create("ScrollingFrame", { Name = "SettingsScroll", Position = UDim2.fromOffset(0, 148), Size = UDim2.new(1, 0, 1, -148), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageColor3 = T.Faint, ScrollBarImageTransparency = 0.35, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, ClipsDescendants = true, ZIndex = 3, Parent = drawer }, {
		create("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14), PaddingBottom = UDim.new(0, 12) }),
		create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})

	------------------------------------------------------------------ new-tab menu
	local popCatcher = create("TextButton", { Name = "MenuCatcher", Text = "", AutoButtonColor = false, Active = true, Selectable = false, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 59, Parent = window })
	local popover = create("Frame", { Name = "NewTabMenu", Size = UDim2.fromOffset(300, 120), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Active = true, Visible = false, ZIndex = 60, Parent = window }, { corner(R.Card), stroke(T.Border, 0.35, 1) })
	label(popover, "OPEN A SECTION", UDim2.new(1, -24, 0, 14), FONT.Bold, T.Faint, UDim2.fromOffset(14, 12), 9)
	local popList = create("ScrollingFrame", { Name = "MenuList", Position = UDim2.fromOffset(6, 34), Size = UDim2.new(1, -12, 1, -42), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = T.Faint, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, ZIndex = 61, Parent = popover }, {
		create("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }),
	})

	------------------------------------------------------------------ resize handles (right edge, bottom edge, corner)
	local handleRight = create("TextButton", { Name = "ResizeRight", Text = "", AutoButtonColor = false, Active = true, Selectable = false, BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, STRIP_H), Size = UDim2.new(0, 5, 1, -(STRIP_H + 14)), ZIndex = 40, Parent = window })
	local handleBottom = create("TextButton", { Name = "ResizeBottom", Text = "", AutoButtonColor = false, Active = true, Selectable = false, BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, -14, 0, 5), ZIndex = 40, Parent = window })
	local handleCorner = create("TextButton", { Name = "ResizeCorner", Text = "", AutoButtonColor = false, Active = true, Selectable = false, BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1), Size = UDim2.fromOffset(14, 14), ZIndex = 41, Parent = window })
	for index = 0, 2 do -- small diagonal grip, purely decorative
		create("Frame", { BackgroundColor3 = T.Faint, BackgroundTransparency = 0.4, BorderSizePixel = 0, Position = UDim2.fromOffset(9 - index * 3, 9 - index * 3), Size = UDim2.fromOffset(2, 2), Active = false, ZIndex = 42, Parent = handleCorner }, { corner(1) })
	end

	------------------------------------------------------------------ launcher (shown while minimized)
	local launcher = create("TextButton", { Name = "DesktopLauncher", Text = "", AutoButtonColor = false, Active = true, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(138, 36), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Visible = false, ZIndex = 5, Parent = controlGui }, { corner(18), stroke(T.Accent, 0.4, 1) })
	launcherScale = create("UIScale", { Scale = 1, Parent = launcher })
	local launcherMark = create("Frame", { Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(24, 24), BackgroundColor3 = T.AccentWash, BorderSizePixel = 0, Active = false, ZIndex = 6, Parent = launcher }, { corner(12) })
	local launcherMarkText = label(launcherMark, "J", UDim2.fromScale(1, 1), FONT.Bold, T.Accent, UDim2.new(), 12)
	launcherMarkText.TextXAlignment = Enum.TextXAlignment.Center
	launcherMarkText.ZIndex = 7
	local launcherText = label(launcher, "JKROUZT", UDim2.new(1, -42, 1, 0), FONT.Bold, T.Text, UDim2.fromOffset(38, 0), 11)
	launcherText.ZIndex = 6

	self.Gui, self.NotificationGui, self.ControlGui = gui, controlGui, controlGui
	self.Root, self.Surface, self.Content, self.Search, self.Theme = root, window, content, search, T
	self._scope = scope
	self._rowScope = Lifecycle.Scope.new("Desktop/Rows", jk.Log)
	self._rows = {}

	------------------------------------------------------------------ window geometry
	local geo = { x = 0, y = 0, w = 1000, h = 640, maxed = false, placed = false }
	local cur = { x = 0, y = 0, w = 1000, h = 640 }
	local layoutTabs, layoutDrawer, closePopover, openPopover, renderCurrent, activate, closeTab, updateLocation, openDrawer, closeDrawer, refreshStatus

	do -- window state survives theme refreshes and style switches (runtime only, never saved to disk)
		local saved = jk.State:Get("runtime.ui.desktopWindow")
		if type(saved) == "table" and type(saved.X) == "number" and type(saved.Y) == "number" and type(saved.W) == "number" and type(saved.H) == "number" then
			geo.x, geo.y, geo.w, geo.h, geo.maxed, geo.placed = saved.X, saved.Y, saved.W, saved.H, saved.Maxed == true, true
		end
	end
	local function saveWindowState()
		jk.State:Set("runtime.ui.desktopWindow", { X = geo.x, Y = geo.y, W = geo.w, H = geo.h, Maxed = geo.maxed })
	end
	local function viewportLogical()
		local size = gui.AbsoluteSize
		local scale = self._scale
		if scale <= 0 then scale = 1 end
		return Vector2.new(size.X / scale, size.Y / scale)
	end
	local function applyGeometry()
		local viewport = viewportLogical()
		if viewport.X <= 0 or viewport.Y <= 0 then return end
		if not geo.placed then
			geo.w = math.floor(math.clamp(viewport.X * 0.62, 880, 1320))
			geo.h = math.floor(math.clamp(viewport.Y * 0.74, 520, 840))
			geo.x = math.floor((viewport.X - geo.w) / 2)
			geo.y = math.floor((viewport.Y - geo.h) / 2)
			geo.placed = true
		end
		local x, y, w, h
		if geo.maxed then
			x, y, w, h = 8, 8, math.max(300, viewport.X - 16), math.max(240, viewport.Y - 16)
		else
			local availW, availH = math.max(300, viewport.X - 16), math.max(240, viewport.Y - 16)
			local minW, minH = math.min(MIN_W, availW), math.min(MIN_H, availH)
			geo.w = math.clamp(geo.w, minW, availW)
			geo.h = math.clamp(geo.h, minH, availH)
			geo.x = math.clamp(geo.x, 8, math.max(8, viewport.X - geo.w - 8))
			geo.y = math.clamp(geo.y, 8, math.max(8, viewport.Y - geo.h - 8))
			x, y, w, h = geo.x, geo.y, geo.w, geo.h
		end
		w, h = math.floor(w), math.floor(h)
		w, h = w - w % 2, h - h % 2 -- even sizes keep the centre anchor on whole pixels
		x, y = math.floor(x), math.floor(y)
		cur.x, cur.y, cur.w, cur.h = x, y, w, h
		window.Position = UDim2.fromOffset(x + w / 2, y + h / 2)
		window.Size = UDim2.fromOffset(w, h)
		shadow.Position = UDim2.fromOffset(x + w / 2, y + h / 2 + 8)
		shadow.Size = UDim2.fromOffset(w + 12, h + 12)
		layoutTabs(false)
		layoutDrawer()
	end
	local function updateScale()
		local screen = gui.AbsoluteSize
		if screen.X <= 0 or screen.Y <= 0 then return end
		local pct = tonumber(jk.State:Get("settings.ui.desktopScale"))
		local scale
		if pct and pct >= 60 then scale = math.clamp(pct / 100, 0.6, 1.8) else scale = autoScale(screen) end
		self._scale = scale
		rootScale.Scale = scale
		root.Size = UDim2.fromScale(1 / scale, 1 / scale)
		launcherScale.Scale = scale
		applyGeometry()
		paintScaleButtons()
	end
	connect(scope, gui:GetPropertyChangedSignal("AbsoluteSize"), updateScale)
	if scope.Subscribe then scope:Subscribe(jk.State, "settings.ui.desktopScale", function() updateScale() end) end

	------------------------------------------------------------------ tab model
	local tabs = {}
	local tabDrag -- { Rec, Start (pointer X), Origin (tab x), Input, Moved }
	local function persistState()
		local keys = {}
		for _, rec in ipairs(tabs) do
			if not rec.Closing then keys[#keys + 1] = rec.Key end
		end
		jk.State:Set("runtime.ui.desktop", { Tabs = keys, Active = self._active or false, Settings = self._drawerOpen == true })
		jk.State:Set("runtime.ui.page", self._active and ("Category:" .. self._active) or "Home")
	end
	local function findTab(key)
		for index, rec in ipairs(tabs) do
			if rec.Key == key and not rec.Closing then return rec, index end
		end
		return nil
	end
	local function liveTabs()
		local out = {}
		for _, rec in ipairs(tabs) do
			if not rec.Closing then out[#out + 1] = rec end
		end
		return out
	end

	local function paintTab(rec, instant)
		if not rec.Frame or not rec.Frame.Parent then return end
		local isActive = rec.Key == self._active
		local hovered = rec.Hover == true
		local function go(instance, props)
			if instant then
				for property, value in pairs(props) do instance[property] = value end
			else
				tween(instance, 0.14, props)
			end
		end
		go(rec.Frame, { BackgroundTransparency = isActive and 0 or (hovered and 0.5 or 1), BackgroundColor3 = isActive and T.Surface2 or T.Surface3 })
		go(rec.Title, { TextColor3 = (isActive or hovered) and T.Text or T.Muted })
		go(rec.Accent, { BackgroundTransparency = isActive and 0 or 1 })
		go(rec.Glow, { BackgroundTransparency = isActive and 0 or 1 })
		local showClose = isActive or (hovered and (rec.TargetW or 0) >= 96)
		rec.Close.Visible = showClose
		rec.Title.Size = UDim2.new(1, -(34 + (showClose and 30 or 8)), 0, TAB_H)
		if rec.WasActive ~= isActive then
			rec.WasActive = isActive
			local loaded = AssetResolver.Apply(rec.IconImage, iconPath(rec.IconName, isActive), 0, IconRegistry.Tint(T, isActive))
			rec.IconImage.Visible = loaded
			rec.Glyph.Visible = not loaded
			rec.Glyph.TextColor3 = isActive and T.Accent or T.Muted
		end
	end

	local function revealTab(rec)
		pcall(function()
			if not rec or not rec.Frame or not rec.TargetX then return end
			local scale = self._scale
			local viewLeft = tabsHost.CanvasPosition.X
			local viewWidth = tabsHost.AbsoluteWindowSize.X
			local left = rec.TargetX * scale
			local right = (rec.TargetX + rec.TargetW) * scale
			if right > viewLeft + viewWidth then
				tabsHost.CanvasPosition = Vector2.new(right - viewWidth + 8, 0)
			elseif left < viewLeft then
				tabsHost.CanvasPosition = Vector2.new(math.max(0, left - 8), 0)
			end
		end)
	end

	layoutTabs = function(animate)
		local avail = math.max(120, cur.w - BRAND_W - CAPTIONS_TOTAL - PLUS_SIZE - 14)
		local count = #liveTabs()
		local width = TAB_MAX
		if count > 0 then width = math.floor(math.clamp(avail / count, TAB_MIN, TAB_MAX)) end
		tabsHost.Size = UDim2.fromOffset(avail, STRIP_H)
		local x = 4
		for _, rec in ipairs(tabs) do
			local tabWidth = rec.Closing and 0 or width
			rec.TargetX, rec.TargetW = x, tabWidth
			if not rec.Closing then x += tabWidth + TAB_GAP end
			if rec.Frame and not rec.Dragging then
				for _, running in ipairs(rec.Tweens) do pcall(function() running:Cancel() end) end
				table.clear(rec.Tweens)
				local goalPosition = UDim2.fromOffset(rec.TargetX, STRIP_H - TAB_H)
				local goalSize = UDim2.fromOffset(tabWidth, TAB_H + 12)
				if animate then
					rec.Tweens[1] = tween(rec.Frame, 0.2, { Position = goalPosition, Size = goalSize }, Enum.EasingStyle.Quint)
				else
					rec.Frame.Position, rec.Frame.Size = goalPosition, goalSize
				end
			end
		end
		tabsHost.CanvasSize = UDim2.fromOffset(x + 4, 0)
		local plusX = BRAND_W + math.min(x, avail) + 2
		local plusPosition = UDim2.fromOffset(plusX, (STRIP_H - PLUS_SIZE) / 2 + 2)
		if animate then tween(plusButton, 0.2, { Position = plusPosition }) else plusButton.Position = plusPosition end
		self._plusX = plusX
		for _, rec in ipairs(tabs) do paintTab(rec, true) end
	end

	local function addTab(entry, key, instant)
		local name = entry.DisplayName or entry.Name
		local rec = { Key = key, Name = name, IconName = iconNameFor(name, key), Tweens = {}, Hover = false, TargetX = 4, TargetW = 0 }
		for _, existing in ipairs(tabs) do
			if not existing.Closing then rec.TargetX = existing.TargetX + existing.TargetW + TAB_GAP end
		end
		local frame = create("TextButton", { Name = "Tab_" .. key, Text = "", AutoButtonColor = false, Active = true, Selectable = false, BackgroundColor3 = T.Surface3, BackgroundTransparency = 1, BorderSizePixel = 0, ClipsDescendants = true, Position = UDim2.fromOffset(rec.TargetX, STRIP_H - TAB_H), Size = UDim2.fromOffset(0, TAB_H + 12), ZIndex = 4, Parent = tabsHost }, { corner(9) })
		rec.Frame = frame
		rec.Glow = create("Frame", { Name = "Glow", BackgroundColor3 = T.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 28), Active = false, ZIndex = 4, Parent = frame }, {
			corner(9),
			create("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.74), NumberSequenceKeypoint.new(1, 1) }) }),
		})
		rec.Accent = create("Frame", { Name = "Accent", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 0), Size = UDim2.new(1, -20, 0, 2), BackgroundColor3 = T.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, Active = false, ZIndex = 6, Parent = frame }, { corner(2) })
		rec.IconImage = create("ImageLabel", { Name = "TabIcon", BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(11, 10), Size = UDim2.fromOffset(14, 14), Image = "", ScaleType = Enum.ScaleType.Fit, Active = false, ZIndex = 6, Parent = frame })
		rec.Glyph = label(frame, string.upper(string.sub(name, 1, 1)), UDim2.fromOffset(14, 14), FONT.Bold, T.Muted, UDim2.fromOffset(11, 10), 10)
		rec.Glyph.TextXAlignment = Enum.TextXAlignment.Center
		rec.Glyph.ZIndex = 6
		rec.Title = label(frame, name, UDim2.new(1, -64, 0, TAB_H), FONT.Medium, T.Muted, UDim2.fromOffset(34, 0), 12)
		rec.Title.TextTruncate = Enum.TextTruncate.AtEnd
		rec.Title.ZIndex = 6
		rec.Close = create("TextButton", { Name = "CloseTab", Text = "", AutoButtonColor = false, Active = true, Selectable = false, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 7), Size = UDim2.fromOffset(20, 20), BackgroundColor3 = T.Surface4, BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ZIndex = 8, Parent = frame }, { corner(6) })
		local closeGlyph = Icon.Create(rec.Close, { Name = "CloseIcon", Kind = "close", Size = 10, Color = T.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 9 })
		table.insert(tabs, rec)

		frame.MouseEnter:Connect(function() rec.Hover = true; paintTab(rec) end)
		frame.MouseLeave:Connect(function() rec.Hover = false; paintTab(rec) end)
		rec.Close.MouseEnter:Connect(function() tween(rec.Close, 0.1, { BackgroundTransparency = 0 }); closeGlyph.SetColor(T.Text) end)
		rec.Close.MouseLeave:Connect(function() tween(rec.Close, 0.12, { BackgroundTransparency = 1 }); closeGlyph.SetColor(T.Muted) end)
		rec.Close.Activated:Connect(function() closeTab(key) end)
		frame.InputBegan:Connect(function(input)
			local inputType = input.UserInputType
			if inputType == Enum.UserInputType.MouseButton3 then
				closeTab(key)
			elseif inputType == Enum.UserInputType.MouseButton1 or inputType == Enum.UserInputType.Touch then
				tabDrag = { Rec = rec, Start = input.Position.X, Origin = rec.TargetX, Input = input, Moved = false }
				if self._active ~= key then activate(key) end
			end
		end)
		if instant then
			layoutTabs(false)
			frame.Size = UDim2.fromOffset(rec.TargetW, TAB_H + 12)
		else
			layoutTabs(true)
		end
		paintTab(rec, true)
		return rec
	end

	local function setSearch(text)
		self._muteSearch = true
		search.Text = text
		self._muteSearch = false
		self._filter = normalize(text)
		clearSearch.Visible = self._filter ~= ""
		locationLabel.Visible = self._filter == ""
	end

	activate = function(key, force)
		if key ~= nil and not findTab(key) then return end
		local changed = key ~= self._active
		local hadFilter = self._filter ~= ""
		self._active = key
		if hadFilter or search.Text ~= "" then setSearch("") end
		for _, rec in ipairs(tabs) do paintTab(rec) end
		updateLocation()
		persistState()
		if changed or hadFilter or force then renderCurrent() end
		if key ~= nil then revealTab(findTab(key)) end
	end

	closeTab = function(key)
		local rec = findTab(key)
		if not rec then return end
		local wasActive = self._active == key
		local nextKey = nil
		if wasActive then
			local live = liveTabs()
			local position = 0
			for index, candidate in ipairs(live) do
				if candidate == rec then position = index end
			end
			local neighbour = live[position + 1] or live[position - 1]
			nextKey = neighbour and neighbour.Key or nil
		end
		rec.Closing = true
		rec.Dragging = false
		if tabDrag and tabDrag.Rec == rec then tabDrag = nil end
		if rec.Frame then tween(rec.Frame, 0.16, { BackgroundTransparency = 1 }) end
		layoutTabs(true)
		task.delay(0.26, function()
			local at = table.find(tabs, rec)
			if at then table.remove(tabs, at) end
			local frame = rec.Frame
			rec.Frame = nil
			if frame then pcall(function() frame:Destroy() end) end
		end)
		if wasActive then
			activate(nextKey, true)
		else
			persistState()
		end
	end

	local function openTab(key)
		local model = navigationModel()
		local entry = NavigationView.Category(model, key)
		if not entry or not entry.Visible then return false end
		local canonical = keyOf(entry)
		if not findTab(canonical) then addTab(entry, canonical, false) end
		activate(canonical, true)
		return true
	end

	-- Tabs whose section was hidden or removed disappear immediately; the page falls back to Home when needed.
	local function pruneTabs()
		local model = navigationModel()
		local removedActive = false
		for index = #tabs, 1, -1 do
			local rec = tabs[index]
			local entry = NavigationView.Category(model, rec.Key)
			if not entry or not entry.Visible then
				if rec.Key == self._active then removedActive = true end
				table.remove(tabs, index)
				if rec.Frame then pcall(function() rec.Frame:Destroy() end) end
			end
		end
		if removedActive then self._active = nil end
		layoutTabs(false)
		return removedActive
	end

	updateLocation = function()
		locationLabel.Text = "jkrouzt://" .. slugOf(self._active or "home")
		search.PlaceholderText = self._active and "Search all features..." or "Search Jkrouzt..."
	end

	------------------------------------------------------------------ tab drag-to-reorder and middle-click, window drag/resize
	local drag -- { Kind = "move" | "resize", Edge, Start, Origin, Input }
	local lastRegionClick = 0
	local function beginWindowDrag(kind, edge, input)
		drag = { Kind = kind, Edge = edge, Start = Vector2.new(input.Position.X, input.Position.Y), Origin = { x = geo.x, y = geo.y, w = geo.w, h = geo.h }, Input = input }
	end
	local function toggleMaximize()
		geo.maxed = not geo.maxed
		maximizeBack.Visible = geo.maxed
		maximizeFront.BackgroundTransparency = geo.maxed and 0 or 1
		applyGeometry()
		saveWindowState()
	end
	connect(scope, dragRegion.InputBegan, function(input)
		local inputType = input.UserInputType
		if inputType ~= Enum.UserInputType.MouseButton1 and inputType ~= Enum.UserInputType.Touch then return end
		local now = os.clock()
		if now - lastRegionClick < 0.35 then
			lastRegionClick = 0
			toggleMaximize()
			return
		end
		lastRegionClick = now
		if not geo.maxed then beginWindowDrag("move", "", input) end
	end)
	local function beginResize(edge, input)
		if geo.maxed then return end
		beginWindowDrag("resize", edge, input)
	end
	connect(scope, handleRight.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then beginResize("r", input) end
	end)
	connect(scope, handleBottom.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then beginResize("b", input) end
	end)
	connect(scope, handleCorner.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then beginResize("rb", input) end
	end)

	if uis then
		connect(scope, uis.InputChanged, function(input)
			local inputType = input.UserInputType
			local isMove = inputType == Enum.UserInputType.MouseMovement
			if drag and (isMove or (inputType == Enum.UserInputType.Touch and input == drag.Input)) then
				local delta = (Vector2.new(input.Position.X, input.Position.Y) - drag.Start) / self._scale
				if drag.Kind == "move" then
					geo.x, geo.y = drag.Origin.x + delta.X, drag.Origin.y + delta.Y
				else
					if string.find(drag.Edge, "r", 1, true) then geo.w = drag.Origin.w + delta.X end
					if string.find(drag.Edge, "b", 1, true) then geo.h = drag.Origin.h + delta.Y end
				end
				applyGeometry()
			end
			if tabDrag and (isMove or (inputType == Enum.UserInputType.Touch and input == tabDrag.Input)) then
				local rec = tabDrag.Rec
				local dx = (input.Position.X - tabDrag.Start) / self._scale
				if not tabDrag.Moved and math.abs(dx) > 6 then
					tabDrag.Moved = true
					rec.Dragging = true
					for _, running in ipairs(rec.Tweens) do pcall(function() running:Cancel() end) end
					table.clear(rec.Tweens)
					if rec.Frame then rec.Frame.ZIndex = 20 end
				end
				if tabDrag.Moved and rec.Frame then
					local maxX = math.max(4, tabsHost.CanvasSize.X.Offset - rec.TargetW - 4)
					local x = math.clamp(tabDrag.Origin + dx, 4, maxX)
					rec.Frame.Position = UDim2.fromOffset(x, STRIP_H - TAB_H)
					local centre = x + rec.TargetW / 2
					local slot, index = 0, 0
					for _, other in ipairs(tabs) do
						if not other.Closing and other ~= rec then
							index += 1
							if other.TargetX + other.TargetW / 2 < centre then slot = index end
						end
					end
					local live = liveTabs()
					local currentIndex = table.find(live, rec) or 1
					if slot + 1 ~= currentIndex then
						local at = table.find(tabs, rec)
						if at then table.remove(tabs, at) end
						-- re-insert so that `slot` live tabs precede it
						local placed, seen = false, 0
						for position = 1, #tabs do
							if not tabs[position].Closing then
								if seen == slot then
									table.insert(tabs, position, rec)
									placed = true
									break
								end
								seen += 1
							end
						end
						if not placed then table.insert(tabs, rec) end
						layoutTabs(true)
						persistState()
					end
				end
			end
		end)
		connect(scope, uis.InputEnded, function(input)
			local inputType = input.UserInputType
			if drag and (input == drag.Input or inputType == Enum.UserInputType.MouseButton1) then
				drag = nil
				saveWindowState()
			end
			if tabDrag and (input == tabDrag.Input or inputType == Enum.UserInputType.MouseButton1) then
				local rec = tabDrag.Rec
				tabDrag = nil
				if rec.Dragging then
					rec.Dragging = false
					if rec.Frame then rec.Frame.ZIndex = 4 end
					layoutTabs(true)
				end
			end
		end)
	end
	-- Mouse wheel over the tab strip scrolls it sideways when there are more tabs than fit.
	connect(scope, tabsHost.InputChanged, function(input)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			local maxX = math.max(0, tabsHost.AbsoluteCanvasSize.X - tabsHost.AbsoluteWindowSize.X)
			tabsHost.CanvasPosition = Vector2.new(math.clamp(tabsHost.CanvasPosition.X - input.Position.Z * 48, 0, maxX), 0)
		end
	end)

	------------------------------------------------------------------ content rendering (shared panels, Desktop sizing)
	local function clearContent()
		self._renderSerial += 1
		self._rowScope:Cleanup()
		table.clear(self._rows)
		for _, child in ipairs(content:GetChildren()) do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then child:Destroy() end
		end
	end
	local function matches(info, model)
		if not NavigationView.FeatureVisible(model or navigationModel(), info) then return false end
		local text = string.lower((info.Name or "") .. " " .. (info.Description or "") .. " " .. (info.Category or ""))
		local query = self._filter
		if query == "" then return true end
		for term in query:gmatch("%S+") do
			if not string.find(text, term, 1, true) then return false end
		end
		return true
	end
	local function controlMetrics()
		return {
			Height = 32, MaxInline = 200, Slider = 170, Dropdown = 170, Keybind = 96, Button = 120, TextInput = 190, Number = 100, Stepper = 120,
			Segment = 54, ColorPicker = 104, Progress = 150, StatusWidth = 104, Toggle = 58, ToggleHeight = 32, ButtonTextSize = 11, Readout = 44,
		}
	end
	local function renderControl(info, rowParent, available)
		return Controls.Render({ Info = info, Parent = rowParent, Scope = self._rowScope, Jkrouzt = jk, Registry = registry, Available = available, Metrics = controlMetrics() })
	end

	local function refreshRow(name)
		local refs = self._rows[name]
		if not refs or not refs.Frame.Parent then return end
		local latest = registry:Describe(name)
		if not latest then return end
		local available = latest.Availability == "Available"
		refs.Description.Text = available and latest.Description or (latest.Reason or "Unavailable")
		refs.Description.TextColor3 = available and T.Muted or (latest.Availability == "Failed" and T.Danger or T.Warning)
		refs.Status.Text = string.upper(latest.Status or latest.Availability or "READY")
		refs.Status.TextColor3 = available and T.Faint or (latest.Availability == "Failed" and T.Danger or T.Warning)
		if refs.ControlType == "Toggle" and refs.Control.RegistryBound then
			refs.Control.SetValue(latest.Enabled, true)
			refs.rail.BackgroundColor3 = latest.Enabled and T.Accent or T.BorderSoft
			tween(refs.rail, 0.14, { Size = UDim2.new(0, latest.Enabled and 3 or 0, 0, 34), BackgroundColor3 = latest.Enabled and T.Accent or T.BorderSoft })
			tween(refs.badge, 0.14, { BackgroundColor3 = latest.Enabled and T.AccentWash or T.Surface })
			tween(refs.badgeText, 0.14, { TextColor3 = latest.Enabled and T.Accent or T.Faint })
		end
	end

	local function fadeInRow(row, order)
		if order > 16 then return end
		local originals = {}
		for _, child in ipairs(row:GetDescendants()) do
			if child:IsA("TextLabel") or child:IsA("TextButton") then
				originals[child] = child.TextTransparency
				child.TextTransparency = 1
			end
		end
		local baseTransparency = row.BackgroundTransparency
		row.BackgroundTransparency = 1
		task.delay(math.min(0.14, order * 0.012), function()
			if not row.Parent then return end
			tween(row, 0.22, { BackgroundTransparency = baseTransparency })
			for child, original in pairs(originals) do
				if child.Parent then tween(child, 0.18, { TextTransparency = original }) end
			end
		end)
	end

	local function renderFeatureRow(info, order)
		if info.Name == "Admin" and type(info.UI) == "table" and info.UI.Control == "AdminCenter" then
			local AdminCenter = ctx.Require("Admin/UI/EmbeddedCenter")
			AdminCenter.Mount(content, jk, self._rowScope, T, order)
			return
		end
		local available = info.Availability == "Available"
		local row = Components.Card(content, { Name = "Feature_" .. info.Name, Size = UDim2.new(1, -4, 0, 68), BackgroundColor3 = T.Surface2, StrokeTransparency = 0.64 })
		row.LayoutOrder = order
		row.ZIndex = 7
		local rail = create("Frame", { Name = "StateRail", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(0, info.Enabled and 3 or 0, 0, 34), BackgroundColor3 = info.Enabled and T.Accent or T.BorderSoft, BorderSizePixel = 0, ZIndex = 9, Parent = row }, { corner(R.Pill) })
		local badge = create("Frame", { Name = "Badge", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 14, 0.5, 0), Size = UDim2.new(0, 36, 0, 36), BackgroundColor3 = info.Enabled and T.AccentWash or T.Surface, BorderSizePixel = 0, ZIndex = 9, Parent = row }, { corner(10), stroke(info.Enabled and T.Accent or T.BorderSoft, 0.72, 1) })
		local glyph = label(badge, string.upper(string.sub(info.Category or "G", 1, 1)), UDim2.fromScale(1, 1), FONT.Bold, info.Enabled and T.Accent or T.Faint, UDim2.new(), 11)
		glyph.TextXAlignment = Enum.TextXAlignment.Center
		local badgeIcon = create("ImageLabel", { Name = "FeatureIcon", BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -11, 1, -11), Image = "", ScaleType = Enum.ScaleType.Fit, ZIndex = 11, Parent = badge })
		local featureIconName = iconNameFor(info.Name, info.Category)
		if AssetResolver.Apply(badgeIcon, iconPath(featureIconName, info.Enabled), 0, IconRegistry.Tint(T, info.Enabled)) then glyph.Visible = false else badgeIcon.Visible = false end
		local title = label(row, info.Name, UDim2.new(1, -210, 0, 20), FONT.Medium, T.Text, UDim2.new(0, 62, 0, 11), 13)
		local desc = label(row, available and info.Description or (info.Reason or "Unavailable"), UDim2.new(1, -210, 0, 18), FONT.Regular, available and T.Muted or (info.Availability == "Failed" and T.Danger or T.Warning), UDim2.new(0, 62, 0, 35), 10)
		desc.TextTruncate = Enum.TextTruncate.AtEnd
		local control, controlType = renderControl(info, row, available)
		local baseHeight = 68
		Controls.Place(control, row, {
			BaseHeight = baseHeight, HeaderHeight = 58, PadX = 14, PadRight = 14, InlineRight = 14, InlineYOffset = 2,
			InlinePad = 14, StackGap = 4, StackBottom = 14, TitleInset = 210, Title = title, Description = desc,
		})
		control.Root.ZIndex = 11
		local function pinHeader()
			if row.Size.Y.Offset ~= baseHeight then
				badge.Position = UDim2.new(0, 14, 0, baseHeight / 2)
				rail.Position = UDim2.new(0, 0, 0, baseHeight / 2)
			end
		end
		pinHeader()
		local placed = control.OnHeightChanged
		control.OnHeightChanged = function(height)
			if placed then placed(height) end
			pinHeader()
		end
		local statusLabel = label(row, string.upper(info.Status or (available and controlType or info.Availability)), UDim2.new(0, 70, 0, 13), FONT.Bold, available and T.Faint or (info.Availability == "Failed" and T.Danger or T.Warning), UDim2.new(1, -84, 0, 7), 8)
		statusLabel.TextXAlignment = Enum.TextXAlignment.Right
		self._rows[info.Name] = { Frame = row, rail = rail, badge = badge, badgeText = glyph, Icon = badgeIcon, IconName = featureIconName, Title = title, Description = desc, Control = control, ControlType = controlType, Status = statusLabel }
		row.MouseEnter:Connect(function()
			tween(row, 0.10, { BackgroundColor3 = T.Surface3 })
		end)
		row.MouseLeave:Connect(function()
			tween(row, 0.12, { BackgroundColor3 = T.Surface2 })
		end)
		fadeInRow(row, order)
	end

	local function renderEmpty(titleText, bodyText, order)
		local box = Components.Card(content, { Size = UDim2.new(1, -4, 0, 108), BackgroundColor3 = T.Surface2, StrokeTransparency = 0.72 })
		box.LayoutOrder = order or 2
		local symbol = create("Frame", { Size = UDim2.new(0, 38, 0, 38), Position = UDim2.new(0, 18, 0.5, -19), BackgroundColor3 = T.Surface3, BorderSizePixel = 0, Parent = box }, { corner(11), stroke(T.BorderSoft, 0.78, 1) })
		label(symbol, "—", UDim2.fromScale(1, 1), FONT.Bold, T.Faint, UDim2.new(), 15).TextXAlignment = Enum.TextXAlignment.Center
		label(box, titleText, UDim2.new(1, -80, 0, 20), FONT.Bold, T.Text, UDim2.new(0, 70, 0, 30), 13)
		label(box, bodyText, UDim2.new(1, -80, 0, 18), FONT.Regular, T.Muted, UDim2.new(0, 70, 0, 54), 10)
	end

	local function renderHome(model)
		clearContent()
		local enabledList = {}
		for _, info in ipairs(registry:List({ Type = "Feature", IncludeHidden = false })) do
			if NavigationView.FeatureVisible(model or navigationModel(), info) and info.Enabled then enabledList[#enabledList + 1] = info end
		end
		HomeDashboard.Build(content, { Jk = jk, Theme = T, Navigation = model, WidthOffset = -4, StartOrder = 1, Navigate = function(target) openTab(target) end })
		local heading = Components.Section(content, { Title = "ACTIVE FEATURES", Description = #enabledList > 0 and "Currently running modules." or "Nothing is currently enabled.", Size = UDim2.new(1, -4, 0, 44) })
		heading.LayoutOrder = 12
		if #enabledList > 0 then
			for index, info in ipairs(enabledList) do renderFeatureRow(info, index + 12) end
		else
			renderEmpty("NOTHING ENABLED", "Open a section from the + button and enable a feature to see it here.", 13)
		end
	end

	local function renderSearch(model)
		clearContent()
		local heading = Components.Section(content, { Title = "SEARCH RESULTS", Description = "Matches across visible sections.", Size = UDim2.new(1, -4, 0, 44) })
		heading.LayoutOrder = 1
		local count = 0
		for _, info in ipairs(registry:List({ Type = "Feature", IncludeHidden = false })) do
			if matches(info, model) then
				count += 1
				renderFeatureRow(info, count + 1)
			end
		end
		if count == 0 then renderEmpty("NO MATCHES", "Try another search term.") end
	end

	local function renderList(category, model)
		clearContent()
		local section = NavigationView.Category(model, category)
		if category == "Supported Games" then SupportedGamesPanel.Render(content, jk, T, { ZIndex = 7 }); return end
		if category == "Script Center" then ScriptCenterPanel.Render(content, jk, T, { Rerender = function() renderCurrent() end }); return end
		if section and section.Kind == "plugin" then PluginPage.Render(content, jk, T, scope, section.Id); return end
		local list = registry:List({ Type = "Feature", Category = category, IncludeHidden = false })
		local heading = Components.Section(content, { Title = (section and section.Name) or category or "GENERAL", Description = "Features available in this section.", Size = UDim2.new(1, -4, 0, 44) })
		heading.LayoutOrder = 1
		local count = 0
		for _, info in ipairs(list) do
			count += 1
			renderFeatureRow(info, count + 1)
		end
		if count == 0 then renderEmpty("NO FEATURES", "This section has no features yet.") end
		if category == "Keybinds" then KeybindPanel.Render(content, jk, T, self._rowScope) end
	end

	renderCurrent = function()
		if self._destroyed then return end
		local model = navigationModel()
		if self._active then
			local entry = NavigationView.Category(model, self._active)
			if not entry or not entry.Visible then
				pruneTabs()
				self._active = nil
				updateLocation()
				persistState()
			end
		end
		content.CanvasPosition = Vector2.new(0, 0)
		if self._filter ~= "" then renderSearch(model)
		elseif self._active == nil then renderHome(model)
		else renderList(self._active, model) end
	end

	------------------------------------------------------------------ search box behaviour
	connect(scope, search:GetPropertyChangedSignal("Text"), function()
		if self._muteSearch then return end
		self._filter = normalize(search.Text)
		clearSearch.Visible = self._filter ~= ""
		locationLabel.Visible = self._filter == ""
		renderCurrent()
	end)
	connect(scope, clearSearch.Activated, function()
		setSearch("")
		renderCurrent()
		search:CaptureFocus()
	end)
	connect(scope, search.Focused, function()
		local outline = omni:FindFirstChildOfClass("UIStroke")
		if outline then tween(outline, 0.14, { Color = T.Accent, Transparency = 0.15 }) end
		omniIcon.SetColor(T.Accent)
		locationLabel.Visible = false
	end)
	connect(scope, search.FocusLost, function(enterPressed)
		local outline = omni:FindFirstChildOfClass("UIStroke")
		if outline then tween(outline, 0.14, { Color = T.Border, Transparency = 0.6 }) end
		omniIcon.SetColor(T.Faint)
		locationLabel.Visible = self._filter == ""
		if enterPressed and self._filter ~= "" then
			-- Like an address bar: a query that names a section opens that section.
			local query = self._filter
			for _, entry in ipairs(NavigationView.Categories(navigationModel())) do
				local name = normalize(entry.DisplayName or entry.Name)
				if name == query or string.sub(name, 1, #query) == query then
					openTab(keyOf(entry))
					return
				end
			end
		end
	end)
	-- The search box accepts focus by click only; make the whole pill clickable.
	connect(scope, omni.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and not search:IsFocused() then search:CaptureFocus() end
	end)

	------------------------------------------------------------------ new-tab menu behaviour
	closePopover = function()
		popover.Visible = false
		popCatcher.Visible = false
		self._popoverOpen = false
	end
	openPopover = function()
		local model = navigationModel()
		local entries = NavigationView.Categories(model)
		for _, child in ipairs(popList:GetChildren()) do
			if child:IsA("GuiObject") then child:Destroy() end
		end
		if #entries == 0 then
			label(popList, "No sections are available.", UDim2.new(1, 0, 0, 30), FONT.Regular, T.Muted, UDim2.new(), 11).LayoutOrder = 1
		end
		for index, entry in ipairs(entries) do
			local key = keyOf(entry)
			local name = entry.DisplayName or entry.Name
			local isOpen = findTab(key) ~= nil
			local row = create("TextButton", { Name = "Row_" .. index, Text = "", AutoButtonColor = false, Active = true, Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = T.Surface3, BackgroundTransparency = 1, BorderSizePixel = 0, LayoutOrder = index, ZIndex = 62, Parent = popList }, { corner(8) })
			local rowIcon = create("ImageLabel", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(14, 14), Image = "", ScaleType = Enum.ScaleType.Fit, Active = false, ZIndex = 63, Parent = row })
			local rowGlyph = label(row, string.upper(string.sub(name, 1, 1)), UDim2.fromOffset(14, 14), FONT.Bold, T.Muted, UDim2.fromOffset(10, 10), 10)
			rowGlyph.TextXAlignment = Enum.TextXAlignment.Center
			rowGlyph.ZIndex = 63
			local loaded = AssetResolver.Apply(rowIcon, iconPath(iconNameFor(name, key), false), 0, IconRegistry.Tint(T, isOpen))
			rowIcon.Visible = loaded
			rowGlyph.Visible = not loaded
			local rowText = label(row, name, UDim2.new(1, -92, 1, 0), FONT.Medium, T.Text, UDim2.fromOffset(34, 0), 12)
			rowText.TextTruncate = Enum.TextTruncate.AtEnd
			rowText.ZIndex = 63
			if isOpen then
				local tag = label(row, "OPEN", UDim2.fromOffset(44, 34), FONT.Bold, T.Accent, UDim2.new(1, -54, 0, 0), 8)
				tag.TextXAlignment = Enum.TextXAlignment.Right
				tag.ZIndex = 63
			end
			row.MouseEnter:Connect(function() tween(row, 0.08, { BackgroundTransparency = 0 }) end)
			row.MouseLeave:Connect(function() tween(row, 0.1, { BackgroundTransparency = 1 }) end)
			row.Activated:Connect(function()
				closePopover()
				openTab(key)
			end)
		end
		local height = math.min(380, 48 + math.max(1, #entries) * 36 + 6, cur.h - STRIP_H - 24)
		popover.Size = UDim2.fromOffset(300, math.max(96, height))
		popover.Position = UDim2.fromOffset(math.clamp((self._plusX or BRAND_W) - 6, 8, math.max(8, cur.w - 308)), STRIP_H + 4)
		popCatcher.Visible = true
		popover.Visible = true
		self._popoverOpen = true
	end
	connect(scope, plusButton.Activated, function()
		if self._popoverOpen then closePopover() else openPopover() end
	end)
	connect(scope, popCatcher.Activated, closePopover)
	connect(scope, plusButton.MouseEnter, function() tween(plusButton, 0.1, { BackgroundTransparency = 0.2 }); plusIcon.SetColor(T.Text) end)
	connect(scope, plusButton.MouseLeave, function() tween(plusButton, 0.12, { BackgroundTransparency = 1 }); plusIcon.SetColor(T.Muted) end)

	------------------------------------------------------------------ settings drawer behaviour
	self._drawerOpen = false
	local drawerScope
	local drawerSerial = 0
	local function drawerWidth() return math.min(DRAWER_W, math.max(300, cur.w - 80)) end
	layoutDrawer = function()
		local width = drawerWidth()
		drawer.Size = UDim2.new(0, width, 1, 0)
		drawer.Position = self._drawerOpen and UDim2.new(1, 0, 0, 0) or UDim2.new(1, width + 40, 0, 0)
	end
	local function destroyDrawerContent()
		if drawerScope then
			drawerScope:Destroy()
			drawerScope = nil
		end
		for _, child in ipairs(drawerScroll:GetChildren()) do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then child:Destroy() end
		end
	end
	openDrawer = function(instant)
		if self._drawerOpen or self._destroyed then return end
		closePopover()
		self._drawerOpen = true
		drawerSerial += 1
		destroyDrawerContent()
		drawerScope = Lifecycle.Scope.new("Desktop/Settings", jk.Log)
		local okRender, renderError = pcall(SettingsPanel.Render, drawerScroll, jk, T, drawerScope)
		if not okRender then
			jk.Log:Warn("Desktop", "settings could not be rendered: %s", tostring(renderError))
			local failed = Components.Section(drawerScroll, { Title = "SETTINGS UNAVAILABLE", Description = "The settings panel raised an error. The rest of the hub is still available.", Size = UDim2.new(1, -4, 0, 44) })
			failed.LayoutOrder = 1
		end
		drawerScroll.CanvasPosition = Vector2.new(0, 0)
		paintScaleButtons()
		local width = drawerWidth()
		drawer.Size = UDim2.new(0, width, 1, 0)
		scrim.Visible, drawer.Visible = true, true
		paintSliders(T.Accent)
		if instant then
			drawer.Position = UDim2.new(1, 0, 0, 0)
			scrim.BackgroundTransparency = 0.55
		else
			drawer.Position = UDim2.new(1, width + 40, 0, 0)
			scrim.BackgroundTransparency = 1
			tween(drawer, 0.3, { Position = UDim2.new(1, 0, 0, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			tween(scrim, 0.3, { BackgroundTransparency = 0.55 })
		end
		persistState()
	end
	closeDrawer = function()
		if not self._drawerOpen then return end
		self._drawerOpen = false
		drawerSerial += 1
		local serial = drawerSerial
		paintSliders(T.Muted)
		local width = drawerWidth()
		tween(drawer, 0.24, { Position = UDim2.new(1, width + 40, 0, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		tween(scrim, 0.24, { BackgroundTransparency = 1 })
		persistState()
		task.delay(0.28, function()
			if self._destroyed or serial ~= drawerSerial then return end
			drawer.Visible, scrim.Visible = false, false
			destroyDrawerContent()
		end)
	end
	connect(scope, settingsButton.Activated, function()
		if self._drawerOpen then closeDrawer() else openDrawer(false) end
	end)
	connect(scope, drawerClose.Activated, closeDrawer)
	connect(scope, scrim.Activated, closeDrawer)
	connect(scope, resetWindow.Activated, function()
		geo.placed, geo.maxed = false, false
		maximizeBack.Visible = false
		maximizeFront.BackgroundTransparency = 1
		applyGeometry()
		saveWindowState()
	end)
	connect(scope, settingsButton.MouseEnter, function() tween(settingsButton, 0.1, { BackgroundTransparency = 0 }); if not self._drawerOpen then paintSliders(T.Text) end end)
	connect(scope, settingsButton.MouseLeave, function() tween(settingsButton, 0.12, { BackgroundTransparency = 0.2 }); paintSliders(self._drawerOpen and T.Accent or T.Muted) end)
	connect(scope, drawerClose.MouseEnter, function() tween(drawerClose, 0.1, { BackgroundColor3 = T.Surface4 }); drawerCloseIcon.SetColor(T.Text) end)
	connect(scope, drawerClose.MouseLeave, function() tween(drawerClose, 0.12, { BackgroundColor3 = T.Surface3 }); drawerCloseIcon.SetColor(T.Muted) end)

	------------------------------------------------------------------ window visibility (show, hide, minimize)
	local function showWindow(animate)
		self._motion += 1
		self._hidden, self._minimized = false, false
		gui.Enabled = true
		window.Visible, shadow.Visible = true, true
		launcher.Visible = false
		if animate and self._ready then
			windowPop.Scale, shadowPop.Scale = 0.94, 0.94
			shadow.BackgroundTransparency = 1
			tween(windowPop, 0.28, { Scale = 1 })
			tween(shadowPop, 0.28, { Scale = 1 })
			tween(shadow, 0.28, { BackgroundTransparency = 0.6 })
		else
			windowPop.Scale, shadowPop.Scale = 1, 1
			shadow.BackgroundTransparency = 0.6
		end
	end
	local function hideWindow(minimize, silent)
		self._motion += 1
		local motion = self._motion
		pcall(function() if search:IsFocused() then search:ReleaseFocus() end end)
		closePopover()
		self._hidden, self._minimized = not minimize, minimize == true
		-- Touch-only devices have no key to bring the window back, so the launcher always stays available there.
		launcher.Visible = (minimize == true or self._touchOnly) and silent ~= true
		if self._ready and silent ~= true then
			tween(windowPop, 0.18, { Scale = 0.94 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
			tween(shadowPop, 0.18, { Scale = 0.94 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
			tween(shadow, 0.18, { BackgroundTransparency = 1 })
			task.delay(0.2, function()
				if motion ~= self._motion or self._destroyed then return end
				gui.Enabled = false
			end)
		else
			gui.Enabled = false
		end
	end

	function self:IsVisible() return not self._hidden and not self._minimized end
	function self:SetVisible(visible, options)
		if self._destroyed then return end
		visible = visible == true
		local shown = self:IsVisible()
		if visible then
			if not shown then showWindow(true) end
		else
			if shown or self._minimized then hideWindow(false, type(options) == "table" and options.Silent == true) end
		end
	end
	function self:SetMinimized(minimized)
		if self._destroyed then return end
		if minimized == true then
			if self:IsVisible() then hideWindow(true, false) end
		else
			if not self:IsVisible() then showWindow(true) end
		end
	end
	function self:Toggle()
		if self:IsVisible() then hideWindow(false, false) else showWindow(true) end
	end

	connect(scope, minimizeButton.Activated, function() hideWindow(true, false) end)
	connect(scope, maximizeButton.Activated, toggleMaximize)
	connect(scope, closeButton.Activated, function()
		hideWindow(false, false)
		if not self._touchOnly and jk.UI and type(jk.UI.Notify) == "function" then
			jk.UI:Notify("Jkrouzt hidden", "Press " .. toggleKeyName .. " to show the hub again.", "Info", 5)
		end
	end)
	connect(scope, launcher.Activated, function() showWindow(true) end)
	for _, entry in ipairs({
		{ Button = minimizeButton, Paint = function(on) minimizeBar.BackgroundColor3 = on and T.Text or T.Muted end },
		{ Button = maximizeButton, Paint = function(on)
			for _, square in ipairs({ maximizeBack, maximizeFront }) do
				local outline = square:FindFirstChildOfClass("UIStroke")
				if outline then outline.Color = on and T.Text or T.Muted end
			end
			maximizeFront.BackgroundColor3 = on and T.Surface3 or T.Background
		end },
	}) do
		connect(scope, entry.Button.MouseEnter, function() tween(entry.Button, 0.1, { BackgroundTransparency = 0 }); entry.Paint(true) end)
		connect(scope, entry.Button.MouseLeave, function() tween(entry.Button, 0.12, { BackgroundTransparency = 1 }); entry.Paint(false) end)
	end
	connect(scope, closeButton.MouseEnter, function() tween(closeButton, 0.1, { BackgroundTransparency = 0.1, BackgroundColor3 = T.Danger }); closeIcon.SetColor(T.White) end)
	connect(scope, closeButton.MouseLeave, function() tween(closeButton, 0.12, { BackgroundTransparency = 1 }); closeIcon.SetColor(T.Muted) end)
	connect(scope, launcher.MouseEnter, function() tween(launcher, 0.1, { BackgroundColor3 = T.Surface3 }) end)
	connect(scope, launcher.MouseLeave, function() tween(launcher, 0.12, { BackgroundColor3 = T.Surface2 }) end)

	------------------------------------------------------------------ keyboard shortcuts
	if uis then
		connect(scope, uis.InputBegan, function(input, processed)
			if processed or self._destroyed or not self:IsVisible() or jk.KeybindCaptureActive then return end
			local key = input.KeyCode
			if key == Enum.KeyCode.Escape then
				if self._popoverOpen then closePopover() elseif self._drawerOpen then closeDrawer() end
				return
			end
			if not (uis:IsKeyDown(Enum.KeyCode.LeftControl) or uis:IsKeyDown(Enum.KeyCode.RightControl)) then return end
			if key == Enum.KeyCode.W then
				if self._active then closeTab(self._active) end
			elseif key == Enum.KeyCode.T then
				if self._popoverOpen then closePopover() else openPopover() end
			elseif key == Enum.KeyCode.L then
				task.defer(function() if not self._destroyed then search:CaptureFocus() end end)
			elseif key == Enum.KeyCode.Tab then
				local live = liveTabs()
				if #live > 1 then
					local step = (uis:IsKeyDown(Enum.KeyCode.LeftShift) or uis:IsKeyDown(Enum.KeyCode.RightShift)) and -1 or 1
					local position = 0
					for index, rec in ipairs(live) do
						if rec.Key == self._active then position = index end
					end
					local nextIndex = ((position - 1 + step) % #live) + 1
					activate(live[nextIndex].Key)
				end
			end
		end)
	end

	------------------------------------------------------------------ status bar + registry changes
	refreshStatus = function()
		local enabled = 0
		for _, info in ipairs(registry:List({ Type = "Feature", IncludeHidden = false })) do
			if info.Enabled then enabled += 1 end
		end
		statusText.Text = enabled > 0 and string.format("Ready   ·   %d feature%s active", enabled, enabled == 1 and "" or "s") or "Ready"
	end
	local unsubscribe = registry:OnChange(function(kind, name)
		if self._destroyed then return end
		if kind == "registered" then
			pruneTabs()
			renderCurrent()
		elseif kind == "status" then
			if self._active == nil and self._filter == "" then renderHome(navigationModel()) else refreshRow(name) end
		end
		refreshStatus()
	end)
	scope:OnCleanup(unsubscribe)

	scope:OnCleanup(function()
		self._destroyed = true
		self._motion += 1
		destroyDrawerContent()
		self._rowScope:Destroy()
		if gui.Parent then gui:Destroy() end
		if controlGui.Parent then controlGui:Destroy() end
	end)

	------------------------------------------------------------------ first build
	gui.Parent = parent
	controlGui.Parent = parent
	updateScale()
	do -- restore tabs: another style's current page always wins, so switching styles never lands on a stale page
		local model = navigationModel()
		local saved = jk.State:Get("runtime.ui.desktop")
		local pendingDrawer = false
		if type(saved) == "table" and type(saved.Tabs) == "table" then
			for _, key in ipairs(saved.Tabs) do
				if type(key) == "string" then
					local entry = NavigationView.Category(model, key)
					if entry and entry.Visible and not findTab(keyOf(entry)) then addTab(entry, keyOf(entry), true) end
				end
			end
			pendingDrawer = saved.Settings == true
		end
		local page = jk.State:Get("runtime.ui.page")
		local activeKey = nil
		if type(page) == "string" then
			local category = page:match("^Category:(.+)$")
			if category then
				local entry = NavigationView.Category(model, category)
				if entry and entry.Visible then
					local canonical = keyOf(entry)
					if not findTab(canonical) then addTab(entry, canonical, true) end
					activeKey = canonical
				end
			elseif page == "Settings" then
				pendingDrawer = true
			end
		end
		self._active = activeKey
		layoutTabs(false)
		for _, rec in ipairs(tabs) do paintTab(rec, true) end
		updateLocation()
		persistState()
		renderCurrent()
		refreshStatus()
		paintScaleButtons()
		if pendingDrawer then openDrawer(true) end
	end

	-- Intro: the window eases in. Tweens are cancelled implicitly if a show or hide request supersedes them.
	windowPop.Scale, shadowPop.Scale = 0.95, 0.95
	shadow.BackgroundTransparency = 1
	tween(windowPop, 0.3, { Scale = 1 })
	tween(shadowPop, 0.3, { Scale = 1 })
	tween(shadow, 0.3, { BackgroundTransparency = 0.6 })
	task.delay(0.4, function()
		if not self._destroyed then self._ready = true end
	end)

	return self
end

return Desktop
