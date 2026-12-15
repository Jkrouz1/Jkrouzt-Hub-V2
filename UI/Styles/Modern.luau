-- UI/Styles/Modern: complete Jkrouzt Modern design system.
-- The renderer owns composition and presentation only. Feature execution remains in Registry/Lifecycle.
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
local EffectManager = ctx.Require("UI/EffectManager")

local Modern = {}
Modern.__index = Modern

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
Modern.Theme = T
Modern.Version = "1.2.3"

local FONT = Components.Font
local R = Components.Radius
local function create(className, props, children)
	return Components.New(className, props, children)
end
local function label(parent, text, size, font, color, position, textSize)
	return Components.Label({ Parent = parent, Text = text, Size = size, Font = font or FONT.Regular, TextColor3 = color or T.Text, Position = position or UDim2.new(), TextSize = textSize or 13 })
end
local function corner(radius) return Components.Corner(radius) end
local function stroke(color, transparency, thickness) return Components.Stroke(color, transparency, thickness) end
local function tween(instance, duration, properties, easing, direction)
	local service = game:GetService("TweenService")
	local info = TweenInfo.new(duration, easing or Enum.EasingStyle.Quint, direction or Enum.EasingDirection.Out)
	local animation = service:Create(instance, info, properties)
	animation:Play()
	return animation
end
local function connect(scope, signal, callback)
	if scope and signal then scope:Connect(signal, callback) end
end

local function iconNameFor(name, category)
    return IconRegistry.ForFeature(name, category)
end
local function iconPath(name, selected) return IconRegistry.Path(name, selected) end

function Modern.new(env)
	local self = setmetatable({}, Modern)
	Components.Theme = T -- applied at construction so a style switch always uses this renderer's tokens
	local jk, scope = env.Jkrouzt, env.Scope
	local registry = jk.Modules
	local function navigationModel() return NavigationView.Build(jk, "Modern") end
	local function encodedPage(name)
		return (name == "Home" or name == "Settings") and name or ("Category:" .. name)
	end
	local rendering = jk.Capabilities:Get("Rendering")
	local ok, parent = rendering:Invoke("GetGuiParent")
	if not ok or not parent then return nil, tostring(parent) end

	local gui = create("ScreenGui", {
		Name = (jk.Config.UI.GuiName or "Jkrouzt") .. "Modern",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 100,
		Enabled = true,
	})
	-- Respect device safe areas (notch / home indicator) when the engine supports it.
	pcall(function() gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
	-- The root is layout-only. It must never be Active: an Active full-screen frame sinks every touch meant for the game.
	local root = create("Frame", { Name = "ModernRoot", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Active = false, Parent = gui })
    local backgroundTexture = create("ImageLabel", { Name = "BackgroundTexture", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = 0.92, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0), ZIndex = 0, Active = false, Parent = root })
    AssetResolver.Apply(backgroundTexture, "UI/Backgrounds/bg-mesh.png", 0.92)
	local screenGlow = create("Frame", { Name = "Ambient", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -80), Size = UDim2.new(0, 660, 0, 430), BackgroundColor3 = T.Accent, BackgroundTransparency = 0.992, BorderSizePixel = 0, ZIndex = 0, Parent = root }, { corner(42) })
	-- Stage: transparent, non-interactive clip region whose lower edge sits inside the dock.
	-- The surface travels through it, so it visibly slides *into* the bar instead of fading in place.
	local stage = create("Frame", { Name = "SurfaceStage", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -52), Size = UDim2.new(1, 0, 1, -52), BackgroundTransparency = 1, BorderSizePixel = 0, Active = false, ClipsDescendants = true, ZIndex = 5, Parent = root })
	local surfaceShadow = create("Frame", { Name = "SurfaceShadow", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -100), Size = UDim2.new(0, 660, 0, 408), BackgroundColor3 = Color3.new(0,0,0), BackgroundTransparency = 0.70, BorderSizePixel = 0, ZIndex = 1, Parent = stage }, { corner(R.Surface) })
	local surface = create("Frame", { Name = "ActiveSurface", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -104), Size = UDim2.new(0, 660, 0, 408), BackgroundColor3 = T.Surface, BorderSizePixel = 0, Active = true, ZIndex = 5, Parent = stage }, { corner(R.Surface), stroke(T.Border, 0.34, 1) })
	local panelTexture = create("ImageLabel", { Name = "PanelTexture", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = 0.78, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1,1), Position = UDim2.fromScale(0,0), ZIndex = 5, Active = false, Selectable = false, Parent = surface })
	pcall(function() panelTexture.ClipsDescendants = true end)
	AssetResolver.Apply(panelTexture, "UI/Effects/panel-mesh-overlay.png", 0.34)
	-- Drifting constellation ambience: same parent and layer as the panel texture, created before the content, owned by this renderer's scope.
	Constellation.Mount(panelTexture.Parent, jk, T, scope, { ZIndex = panelTexture.ZIndex })
	-- User scale is applied per element (around its anchor) so layout geometry always follows the real viewport.
	local scaleTargets = {
		create("UIScale", { Scale = 1, Parent = screenGlow }),
		create("UIScale", { Scale = 1, Parent = surfaceShadow }),
		create("UIScale", { Scale = 1, Parent = surface }),
	}
	local surfaceFill = create("UIGradient", { Color = ColorSequence.new(T.Surface2, T.Surface), Rotation = 90, Transparency = NumberSequence.new(0.94), Parent = surface })
	local topAccent = create("Frame", { Name = "TopAccent", Size = UDim2.new(0, 78, 0, 2), Position = UDim2.new(0, 20, 0, 0), BackgroundColor3 = T.Accent, BorderSizePixel = 0, ZIndex = 8, Parent = surface }, { corner(R.Pill) })
	local divider = Components.Line(surface, { Position = UDim2.new(0, 18, 0, 132), Size = UDim2.new(1, -36, 0, 1), Transparency = 0.52 })
	divider.ZIndex = 7

	local header = create("Frame", { Name = "Header", BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 10), Size = UDim2.new(1, -36, 0, 112), ZIndex = 7, Parent = surface })
	local eyebrowMark = create("Frame", { Size = UDim2.new(0, 18, 0, 2), Position = UDim2.new(0, 0, 0, 5), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Parent = header }, { corner(R.Pill) })
	local eyebrow = label(header, "JKROUZT  /  MODERN", UDim2.new(1, -24, 0, 14), FONT.Bold, T.Faint, UDim2.new(0, 26, 0, 0), 8)
	local title = label(header, "CONTROL CENTER", UDim2.new(1, -24, 0, 24), FONT.Bold, T.Text, UDim2.new(0, 0, 0, 18), 17)
	local subtitle = label(header, "Command, inspect, and shape the current runtime.", UDim2.new(1, -24, 0, 15), FONT.Regular, T.Muted, UDim2.new(0, 0, 0, 44), 10)
	subtitle.TextTruncate = Enum.TextTruncate.AtEnd

	local status = create("Frame", { Name = "Status", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 88, 0, 25), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Parent = header }, { corner(R.Pill), stroke(T.Border, 0.68, 1) })
	local statusDot = create("Frame", { Size = UDim2.new(0, 6, 0, 6), Position = UDim2.new(0, 9, 0.5, -3), BackgroundColor3 = T.Success, BorderSizePixel = 0, Parent = status }, { corner(R.Pill) })
	local statusText = label(status, "READY", UDim2.new(1, -24, 1, 0), FONT.Bold, T.Muted, UDim2.new(0, 21, 0, 0), 8)

	local searchHolder = create("Frame", { Name = "SearchHolder", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 70), Size = UDim2.new(0, 244, 0, 34), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Parent = header }, { corner(R.Control), stroke(T.Border, 0.67, 1) })
	local searchNative = Icon.Create(searchHolder, { Name = "SearchIcon", Kind = "search", Size = 14, Color = T.Faint, Position = UDim2.new(0, 10, 0.5, -7), ZIndex = 9 })
	local search = create("TextBox", { Name = "Search", PlaceholderText = "Search features...", Text = "", ClearTextOnFocus = false, BackgroundTransparency = 1, BorderSizePixel = 0, TextColor3 = T.Text, PlaceholderColor3 = T.Faint, Font = FONT.Regular, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -62, 1, 0), Position = UDim2.new(0, 31, 0, 0), ZIndex = 8, Parent = searchHolder })
	local clearSearch = create("TextButton", { Name = "Clear", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -5, 0.5, 0), Size = UDim2.new(0, 22, 0, 22), BackgroundColor3 = T.Surface3, BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Text = "×", TextColor3 = T.Faint, Font = FONT.Bold, TextSize = 14, Visible = false, ZIndex = 9, Parent = searchHolder }, { corner(R.Pill) })

	local content
	local separatorHandle
	local headerCollapsed = false
	local headerTweens = {}
	local function cancelHeaderTweens()
		for _, activeTween in ipairs(headerTweens) do pcall(function() activeTween:Cancel() end) end
		table.clear(headerTweens)
	end
	local function applyHeaderCollapse(animateChange)
		local compact = self._compact == true
		local headerHeight = headerCollapsed and 30 or (compact and 86 or 78)
		local dividerY = headerCollapsed and 48 or (compact and 94 or 96)
		local contentY = headerCollapsed and 60 or (compact and 104 or 106)
		local contentBottom = headerCollapsed and -74 or (compact and -116 or -122)
		local inset = compact and 16 or 18
		if headerCollapsed then
			eyebrow.Visible = false
			subtitle.Visible = false
			searchHolder.Visible = false
			title.Text = "JKROUZT  /  MODERN"
			title.TextSize = 13
			title.Position = UDim2.new(0, 0, 0, 2)
			title.Size = UDim2.new(1, -8, 0, 24)
		else
			title.Text = "CONTROL CENTER"
			title.TextSize = 17
			title.Position = UDim2.new(0, 0, 0, 18)
			title.Size = UDim2.new(1, compact and -8 or -250, 0, 24)
			eyebrow.Visible = true
			subtitle.Visible = true
			searchHolder.Visible = true
		end
		cancelHeaderTweens()
		local targets = {
			{ Instance = header, Properties = { Size = UDim2.new(1, compact and -32 or -36, 0, headerHeight) } },
			{ Instance = divider, Properties = { Position = UDim2.new(0, inset, 0, dividerY) } },
			{ Instance = content, Properties = { Position = UDim2.new(0, inset, 0, contentY), Size = UDim2.new(1, compact and -32 or -36, 1, contentBottom) } },
		}
		if separatorHandle then
			targets[#targets + 1] = { Instance = separatorHandle, Properties = { Position = UDim2.new(0.5, 0, 0, dividerY) } }
		end
		if animateChange then
			local TweenService = game:GetService("TweenService")
			local info = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			for _, target in ipairs(targets) do
				local activeTween = TweenService:Create(target.Instance, info, target.Properties)
				headerTweens[#headerTweens + 1] = activeTween
				activeTween:Play()
			end
		else
			for _, target in ipairs(targets) do
				for property, value in pairs(target.Properties) do target.Instance[property] = value end
			end
		end
		header:SetAttribute("Collapsed", headerCollapsed)
	end

	separatorHandle = create("TextButton", {
		Name = "HeaderCollapseHandle", BackgroundTransparency = 1, BorderSizePixel = 0,
		Text = "", AutoButtonColor = false, Active = true, Selectable = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 96), Size = UDim2.fromOffset(58, 12),
		ZIndex = 35, Parent = surface,
	})
	local separatorGrip = create("Frame", {
		Name = "SeparatorGrip", AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(42, 3),
		BackgroundColor3 = T.Faint, BackgroundTransparency = 0.28,
		BorderSizePixel = 0, Active = false, ZIndex = 36, Parent = separatorHandle,
	}, { corner(R.Pill) })
	local separatorStart, separatorDragging = nil, false
	local uis = jk.Services and jk.Services.UserInputService
	connect(scope, separatorHandle.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			separatorStart = input.Position
			separatorDragging = true
		end
	end)
	if uis then
		connect(scope, uis.InputChanged, function(input)
			if not separatorDragging or not separatorStart then return end
			if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
			local delta = input.Position.Y - separatorStart.Y
			if delta < -18 then
				headerCollapsed = true
				separatorDragging = false
				applyHeaderCollapse(true)
			elseif delta > 18 then
				headerCollapsed = false
				separatorDragging = false
				applyHeaderCollapse(true)
			end
		end)
		connect(scope, uis.InputEnded, function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				separatorDragging, separatorStart = false, nil
			end
		end)
	end
	
	content = create("ScrollingFrame", { Name = "Content", BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 18, 0, 142), Size = UDim2.new(1, -36, 1, -158), ScrollBarThickness = 3, ScrollBarImageColor3 = T.Faint, ScrollBarImageTransparency = 0.35, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, ClipsDescendants = true, ZIndex = 6, Parent = surface }, {
		create("UIPadding", { PaddingBottom = UDim.new(0, 8) }),
		create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	applyHeaderCollapse(false)

	local dockShadow = create("Frame", { Name = "DockShadow", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -18), Size = UDim2.new(0, 620, 0, 60), BackgroundColor3 = Color3.new(0,0,0), BackgroundTransparency = 0.62, BorderSizePixel = 0, ZIndex = 1, Parent = root }, { corner(R.Dock) })
	local dock = create("Frame", { Name = "CommandDock", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -22), Size = UDim2.new(0, 620, 0, 60), BackgroundColor3 = T.Surface, BorderSizePixel = 0, Active = true, ZIndex = 20, Parent = root }, { corner(R.Dock), stroke(T.Border, 0.32, 1) })
	create("UIGradient", { Color = ColorSequence.new(T.Surface3, T.Surface), Rotation = 90, Transparency = NumberSequence.new(0.94), Parent = dock })
	scaleTargets[#scaleTargets + 1] = create("UIScale", { Scale = 1, Parent = dock })
	scaleTargets[#scaleTargets + 1] = create("UIScale", { Scale = 1, Parent = dockShadow })

	local logo = create("TextButton", { Name = "Logo", Active = true, AutoButtonColor = false, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 7, 0.5, 0), Size = UDim2.new(0, 44, 0, 44), BackgroundColor3 = T.Surface3, BorderSizePixel = 0, Text = "J", Font = FONT.Bold, TextSize = 16, TextColor3 = T.Text, ZIndex = 40, Parent = dock }, { corner(13), stroke(T.Border, 0.50, 1) })
	local logoImage = create("ImageLabel", { Name = "BrandMark", BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5,0.5), Position = UDim2.fromScale(0.5,0.47), Size = UDim2.new(1,-8,1,-8), Image = "", ScaleType = Enum.ScaleType.Fit, ZIndex = 42, Parent = logo })
	if AssetResolver.Apply(logoImage, "Branding/jk-mark.png", 0) then logo.Text = ""; logoImage.ImageTransparency = 1 else logoImage.Visible = false end
	local logoRule = create("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -7), Size = UDim2.new(0, 14, 0, 2), BackgroundColor3 = T.Accent, BorderSizePixel = 0, ZIndex = 41, Parent = logo }, { corner(R.Pill) })

	local navViewport = create("Frame", { Name = "NavigationViewport", BackgroundTransparency = 1, ClipsDescendants = true, Size = UDim2.new(1, -58, 1, 0), Position = UDim2.new(0, 58, 0, 0), ZIndex = 30, Parent = dock })
	local nav = create("ScrollingFrame", { Name = "Navigation", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollingDirection = Enum.ScrollingDirection.X, ScrollBarThickness = 0, Parent = navViewport }, { create("UIPadding", { PaddingLeft = UDim.new(0, 7), PaddingRight = UDim.new(0, 8) }), create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Left, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }) })

	self.Gui = gui
	self.Root = root
	self.Surface = surface
	self.Dock = dock
	self.Opener = logo
	self.Content = content
	self.Search = search
	self.Theme = T
	self._scope = scope
	self._rowScope = Lifecycle.Scope.new("Modern/Rows", jk.Log)
	self._buttons = {}
	self._navIcons = {}
	self._rows = {}
	local savedPage = env.Jkrouzt.State:Get("runtime.ui.page")
	local initialPage, pageFallback = NavigationView.ResolvePage(navigationModel(), savedPage)
	if pageFallback then jk.State:Set("runtime.ui.page", "Home") end
	self._selected = initialPage
	self._filter = ""
	self._hidden = false
	self._compact = false
	self._maxSizingUnlocked = jk.State:Get("settings.ui.modernMaxSizing") == true
	local savedScale = jk.State:Get("settings.ui.scale")
	local initialScaleMax = self._maxSizingUnlocked and 1.35 or 1.08
	self._userScale = type(savedScale) == "number" and math.clamp(savedScale / 100, 0.82, initialScaleMax) or 1
	self._serial = 0
	self._ready = false
	self._renderSerial = 0
	self._destroyed = false

	local COLLAPSED_W = 58
	local geo = { scale = 1, surfaceW = 660, surfaceH = 408, dockW = 620, dockH = 60, dockBottom = 22, surfaceBottom = 104, stageBottom = 52 }
	self._geo = geo
	local function surfaceRest() return UDim2.new(0.5, 0, 1, -(geo.surfaceBottom - geo.stageBottom)) end
	local function surfaceTucked() return UDim2.new(0.5, 0, 1, math.ceil(geo.surfaceH * geo.scale) + 28) end
	local function shadowRest() return UDim2.new(0.5, 0, 1, -(geo.surfaceBottom - geo.stageBottom) + 4) end
	local function shadowTucked() return UDim2.new(0.5, 0, 1, math.ceil(geo.surfaceH * geo.scale) + 32) end
	local function dockOpenSize() return UDim2.new(0, geo.dockW, 0, geo.dockH) end
	local function dockCollapsedSize() return UDim2.new(0, COLLAPSED_W, 0, geo.dockH) end
	local function dockOpenPos(extra) return UDim2.new(0.5, 0, 1, -geo.dockBottom + (extra or 0)) end
	-- Collapsed dock keeps the J (its left edge) where it was; only the right side retracts.
	local function dockCollapsedPos(extra)
		return UDim2.new(0.5, math.floor(-(geo.dockW * geo.scale) / 2 + (COLLAPSED_W * geo.scale) / 2 + 0.5), 1, -geo.dockBottom + (extra or 0))
	end

	-- Final, non-animated layout for the current open/collapsed state.
	local function snap()
		local open = not self._hidden
		stage.Position = UDim2.new(0.5, 0, 1, -geo.stageBottom)
		stage.Size = UDim2.new(1, 0, 1, -geo.stageBottom)
		surface.Position = open and surfaceRest() or surfaceTucked()
		surfaceShadow.Position = open and shadowRest() or shadowTucked()
		surface.Visible, surfaceShadow.Visible = open, open
		surface.Active = open
		surface.BackgroundTransparency = open and 0 or 1
		surfaceShadow.BackgroundTransparency = open and 0.70 or 1
		local surfaceStroke = surface:FindFirstChildOfClass("UIStroke")
		if surfaceStroke then surfaceStroke.Transparency = open and 0.34 or 1 end
		dock.Size = open and dockOpenSize() or dockCollapsedSize()
		dock.Position = open and dockOpenPos() or dockCollapsedPos()
		dockShadow.Size = dock.Size
		dockShadow.Position = open and dockOpenPos(4) or dockCollapsedPos(4)
		navViewport.Visible = open
	end

	local function updateScale()
		-- Use the real viewport (ScreenGui), never a scaled element, so scaling cannot feed back into layout.
		local screen = gui.AbsoluteSize
		local width, height = screen.X, screen.Y
		if width <= 0 or height <= 0 then return end
		local scaleMax = self._maxSizingUnlocked and 1.35 or 1.08
		local s = math.clamp(self._userScale, 0.82, scaleMax)
		self._userScale = s
		local logicalWidth, logicalHeight = width / s, height / s
		local compact = logicalWidth < 590 or logicalHeight < 560
		self._compact = compact
		local dockH = compact and 58 or 60
		local dockBottom = height < 420 and 10 or 22
		local surfaceBottom = dockBottom + math.ceil(dockH * s) + 14
		local maxSurfaceWidth = self._maxSizingUnlocked and 900 or 660
		local maxDockWidth = self._maxSizingUnlocked and 840 or 620
		local maxSurfaceHeight = self._maxSizingUnlocked and 560 or 418
		local surfaceW = math.min(maxSurfaceWidth, math.max(288, logicalWidth - 18))
		local dockW = math.min(maxDockWidth, math.max(288, logicalWidth - 18))
		local surfaceH = math.clamp((height - surfaceBottom - 8) / s, 150, maxSurfaceHeight)
		geo.scale, geo.surfaceW, geo.surfaceH, geo.dockW, geo.dockH = s, surfaceW, surfaceH, dockW, dockH
		geo.dockBottom, geo.surfaceBottom = dockBottom, surfaceBottom
		geo.stageBottom = dockBottom + math.floor(dockH * s * 0.5)
		for _, scaler in ipairs(scaleTargets) do scaler.Scale = s end
		surface.Size = UDim2.new(0, surfaceW, 0, surfaceH)
		surfaceShadow.Size = surface.Size
		screenGlow.Size = UDim2.new(0, surfaceW + 54, 0, surfaceH + 42)
		screenGlow.Position = UDim2.new(0.5, 0, 1, -(surfaceBottom - 24))
		stage.Position = UDim2.new(0.5, 0, 1, -geo.stageBottom)
		stage.Size = UDim2.new(1, 0, 1, -geo.stageBottom)
		if not self._ready then -- before the intro finishes, snap() is not allowed to run
			dock.Size = dockOpenSize()
			dockShadow.Size = dockOpenSize()
		end
		if compact then
			header.Position = UDim2.new(0, 16, 0, 8)
			header.Size = UDim2.new(1, -32, 0, 86)
			status.Visible = false
			searchHolder.AnchorPoint = Vector2.new(0, 0)
			searchHolder.Position = UDim2.new(0, 0, 0, 62)
			searchHolder.Size = UDim2.new(1, 0, 0, 32)
			divider.Position = UDim2.new(0, 16, 0, 94)
			divider.Size = UDim2.new(1, -32, 0, 1)
			content.Position = UDim2.new(0, 16, 0, 104)
			content.Size = UDim2.new(1, -32, 1, -116)
			eyebrow.Size = UDim2.new(1, -8, 0, 14)
			title.Size = UDim2.new(1, -8, 0, 23)
			subtitle.Size = UDim2.new(1, -8, 0, 16)
		else
			header.Position = UDim2.new(0, 18, 0, 10)
			header.Size = UDim2.new(1, -36, 0, 78)
			status.Visible = true
			searchHolder.AnchorPoint = Vector2.new(1, 0)
			searchHolder.Position = UDim2.new(1, 0, 0, 37)
			searchHolder.Size = UDim2.new(0, 244, 0, 34)
			divider.Position = UDim2.new(0, 18, 0, 96)
			divider.Size = UDim2.new(1, -36, 0, 1)
			content.Position = UDim2.new(0, 18, 0, 106)
			content.Size = UDim2.new(1, -36, 1, -122)
			eyebrow.Size = UDim2.new(1, -210, 0, 14)
			title.Size = UDim2.new(1, -210, 0, 24)
			subtitle.Size = UDim2.new(1, -210, 0, 17)
		end
		if headerCollapsed then
			separatorHandle.Position = UDim2.new(0.5, 0, 0, 48)
		else
			separatorHandle.Position = UDim2.new(0.5, 0, 0, self._compact and 94 or 96)
		end
		applyHeaderCollapse(false)
		jk.State:Set("settings.ui.scale", math.floor(self._userScale * 100 + 0.5))
		if self._ready then snap() end
	end
	connect(scope, gui:GetPropertyChangedSignal("AbsoluteSize"), updateScale)

	local introTweens = {}
	local restoreShell -- assigned with the intro; makes every shell element fully visible
	local function releaseFocus()
		if search:IsFocused() then search:ReleaseFocus() end
	end
	local function stale(serial) return serial ~= self._serial or self._destroyed end

	-- Close: the workspace slides down into the bar, then the bar retracts left into the J, which stays behind.
	local function collapse()
		self._hidden = true
		self._serial += 1
		local serial = self._serial
		releaseFocus()
		surface.Active = false -- stop intercepting touch the moment closing begins
		local surfaceStroke = surface:FindFirstChildOfClass("UIStroke")
		tween(surface, 0.30, { Position = surfaceTucked(), BackgroundTransparency = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
		tween(surfaceShadow, 0.30, { Position = shadowTucked(), BackgroundTransparency = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
		if surfaceStroke then tween(surfaceStroke, 0.20, { Transparency = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In) end
		task.delay(0.24, function()
			if stale(serial) then return end
			tween(dock, 0.36, { Size = dockCollapsedSize(), Position = dockCollapsedPos() }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
			tween(dockShadow, 0.36, { Size = dockCollapsedSize(), Position = dockCollapsedPos(4) }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
		end)
		task.delay(0.34, function()
			if stale(serial) then return end
			surface.Visible, surfaceShadow.Visible = false, false
		end)
		task.delay(0.64, function()
			if not stale(serial) then snap() end
		end)
	end

	-- Open: the J grows back into the bar, then the workspace rises out of it.
	local function expand()
		self._hidden = false
		self._serial += 1
		local serial = self._serial
		navViewport.Visible = true
		tween(dock, 0.34, { Size = dockOpenSize(), Position = dockOpenPos() }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
		tween(dockShadow, 0.34, { Size = dockOpenSize(), Position = dockOpenPos(4) }, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
		task.delay(0.20, function()
			if stale(serial) then return end
			if not surface.Visible then
				surface.Position, surfaceShadow.Position = surfaceTucked(), shadowTucked()
				surface.BackgroundTransparency, surfaceShadow.BackgroundTransparency = 1, 1
				surface.Visible, surfaceShadow.Visible = true, true
			end
			surface.Active = true
			local surfaceStroke = surface:FindFirstChildOfClass("UIStroke")
			tween(surface, 0.40, { Position = surfaceRest(), BackgroundTransparency = 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			tween(surfaceShadow, 0.40, { Position = shadowRest(), BackgroundTransparency = 0.70 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			if surfaceStroke then tween(surfaceStroke, 0.30, { Transparency = 0.34 }) end
		end)
		task.delay(0.66, function()
			if not stale(serial) then snap() end
		end)
	end

	local function setVisible(visible)
		visible = visible == true
		if visible == (not self._hidden) then return end
		if not self._ready then
			-- Requested during the intro: cancel it and jump straight to the final layout.
			for _, running in ipairs(introTweens) do pcall(function() running:Cancel() end) end
			table.clear(introTweens)
			if restoreShell then restoreShell() end
			self._hidden = not visible
			self._serial += 1
			self._ready = true
			snap()
			return
		end
		if visible then expand() else collapse() end
	end
	function self:SetVisible(visible) setVisible(visible) end
	function self:IsVisible() return not self._hidden end
	function self:Toggle() setVisible(self._hidden) end

	-- The J is both the dock handle and the collapsed state. Activated is touch/mouse agnostic.
	connect(scope, logo.Activated, function() self:Toggle() end)
	connect(scope, logo.MouseEnter, function() tween(logo, 0.10, { BackgroundColor3 = T.Surface4 }); tween(logoRule, 0.10, { Size = UDim2.new(0, 18, 0, 2) }) end)
	connect(scope, logo.MouseLeave, function() tween(logo, 0.12, { BackgroundColor3 = T.Surface3 }); tween(logoRule, 0.12, { Size = UDim2.new(0, 14, 0, 2) }) end)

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
		local query = string.lower(tostring(self._filter or "")):gsub("^%s+", ""):gsub("%s+$", "")
		if query == "" then return true end
		-- All query terms must match, but may appear in different fields/order.
		for term in query:gmatch("%S+") do
			if not string.find(text, term, 1, true) then return false end
		end
		return true
	end
	-- Control rendering lives in UI/Controls so Classic, Modern and Mobile share one implementation.
	local function controlMetrics()
		local compact = self._compact
		return {
			Height = 30, MaxInline = compact and 124 or 150, Slider = compact and 100 or 120, Dropdown = compact and 108 or 126,
			Keybind = 82, Button = compact and 92 or 104, TextInput = compact and 112 or 140, Number = 88, Stepper = 108,
			Segment = 48, ColorPicker = 94, Progress = compact and 100 or 120, StatusWidth = 94, Toggle = 54, ToggleHeight = 30,
			ButtonTextSize = 9, Readout = 38,
		}
	end

	local function renderControl(info, parent, available)
		return Controls.Render({
			Info = info,
			Parent = parent,
			Scope = self._rowScope,
			Jkrouzt = jk,
			Registry = registry,
			Available = available,
			Metrics = controlMetrics(),
		})
	end

	local function refreshRow(name)
		local refs = self._rows[name]
		if not refs or not refs.Frame.Parent then return end
		local latest = registry:Describe(name); if not latest then return end
		local available = latest.Availability == "Available"
		refs.Description.Text = available and latest.Description or (latest.Reason or "Unavailable")
		refs.Description.TextColor3 = available and T.Muted or (latest.Availability == "Failed" and T.Danger or T.Warning)
		refs.Status.Text = string.upper(latest.Status or latest.Availability or "READY")
		refs.Status.TextColor3 = available and T.Faint or (latest.Availability == "Failed" and T.Danger or T.Warning)
		if refs.ControlType == "Toggle" and refs.Control.RegistryBound then
			refs.Control.SetValue(latest.Enabled, true)
			refs.rail.BackgroundColor3 = latest.Enabled and T.Accent or T.BorderSoft
			tween(refs.rail, 0.14, { Size = UDim2.new(0, latest.Enabled and 3 or 0, 0, 32), BackgroundColor3 = latest.Enabled and T.Accent or T.BorderSoft })
			tween(refs.badge, 0.14, { BackgroundColor3 = latest.Enabled and T.AccentWash or T.Surface })
			tween(refs.badgeText, 0.14, { TextColor3 = latest.Enabled and T.Accent or T.Faint })
		end
	end

	local function renderFeatureRow(info, order)
		if info.Name == "Admin" and type(info.UI) == "table" and info.UI.Control == "AdminCenter" then
			local AdminCenter = ctx.Require("Admin/UI/EmbeddedCenter")
			AdminCenter.Mount(content, jk, self._rowScope, T, order)
			return
		end
		local available = info.Availability == "Available"
		local row = Components.Card(content, { Name = "Feature_" .. info.Name, Size = UDim2.new(1, -4, 0, self._compact and 76 or 72), BackgroundColor3 = T.Surface2, StrokeTransparency = 0.64 })
		row.LayoutOrder = order
		row.ZIndex = 7
		local rail = create("Frame", { Name = "StateRail", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(0, info.Enabled and 3 or 0, 0, 32), BackgroundColor3 = info.Enabled and T.Accent or T.BorderSoft, BorderSizePixel = 0, ZIndex = 9, Parent = row }, { corner(R.Pill) })
		local badge = create("Frame", { Name = "Badge", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 12, 0.5, 0), Size = UDim2.new(0, 32, 0, 32), BackgroundColor3 = info.Enabled and T.AccentWash or T.Surface, BorderSizePixel = 0, ZIndex = 9, Parent = row }, { corner(10), stroke(info.Enabled and T.Accent or T.BorderSoft, 0.72, 1) })
		local glyph = label(badge, string.upper(string.sub(info.Category or "G", 1, 1)), UDim2.fromScale(1, 1), FONT.Bold, info.Enabled and T.Accent or T.Faint, UDim2.new(), 9); glyph.TextXAlignment = Enum.TextXAlignment.Center
		local badgeIcon = create("ImageLabel", { Name = "FeatureIcon", BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5,0.5), Position = UDim2.fromScale(0.5,0.5), Size = UDim2.new(1,-10,1,-10), Image = "", ScaleType = Enum.ScaleType.Fit, ZIndex = 11, Parent = badge })
		local featureIconName = iconNameFor(info.Name, info.Category)
		if AssetResolver.Apply(badgeIcon, iconPath(featureIconName, info.Enabled), 0, IconRegistry.Tint(T, info.Enabled)) then glyph.Visible = false else badgeIcon.Visible = false end
		local title = label(row, info.Name, UDim2.new(1, self._compact and -158 or -184, 0, 19), FONT.Medium, T.Text, UDim2.new(0, 54, 0, 9), 12)
		local desc = label(row, available and info.Description or (info.Reason or "Unavailable"), UDim2.new(1, self._compact and -158 or -184, 0, 18), FONT.Regular, available and T.Muted or (info.Availability == "Failed" and T.Danger or T.Warning), UDim2.new(0, 54, 0, 31), 9)
		desc.TextTruncate = Enum.TextTruncate.AtEnd
		local control, controlType = renderControl(info, row, available)
		local baseHeight = self._compact and 76 or 72
		Controls.Place(control, row, {
			BaseHeight = baseHeight, HeaderHeight = 56, PadX = 12, PadRight = 12, InlineRight = 12, InlineYOffset = 3,
			InlinePad = 12, StackGap = 4, StackBottom = 12, TitleInset = self._compact and 158 or 184, Title = title, Description = desc,
		})
		control.Root.ZIndex = 11
		-- Tall (stacked) rows keep the glyph badge and state rail beside the header instead of floating mid-row.
		local function pinHeader()
			if row.Size.Y.Offset ~= baseHeight then
				badge.Position = UDim2.new(0, 12, 0, baseHeight / 2)
				rail.Position = UDim2.new(0, 0, 0, baseHeight / 2)
			end
		end
		pinHeader()
		local placed = control.OnHeightChanged
		control.OnHeightChanged = function(height)
			if placed then placed(height) end
			pinHeader()
		end
		local statusLabel = label(row, string.upper(info.Status or (available and controlType or info.Availability)), UDim2.new(0, 62, 0, 13), FONT.Bold, available and T.Faint or (info.Availability == "Failed" and T.Danger or T.Warning), UDim2.new(1, -74, 0, 7), 7)
		statusLabel.TextXAlignment = Enum.TextXAlignment.Right
		self._rows[info.Name] = { Frame = row, rail = rail, badge = badge, badgeText = glyph, Icon = badgeIcon, IconName = featureIconName, Title = title, Description = desc, Control = control, ControlType = controlType, Status = statusLabel }

		connect(self._rowScope, row.MouseEnter, function()
			tween(row, 0.10, { BackgroundColor3 = T.Surface3 })
			tween(badge, 0.10, { BackgroundColor3 = info.Enabled and T.Surface4 or T.Surface2 })
		end)
		connect(self._rowScope, row.MouseLeave, function()
			tween(row, 0.12, { BackgroundColor3 = T.Surface2 })
			tween(badge, 0.12, { BackgroundColor3 = info.Enabled and T.AccentWash or T.Surface })
		end)

		row.Position = UDim2.new(0, 8, 0, row.Position.Y.Offset)
		row.BackgroundTransparency = 1
		for _, child in ipairs(row:GetDescendants()) do
			if child:IsA("TextLabel") or child:IsA("TextButton") then child.TextTransparency = 1 end
		end
		local orderDelay = math.min(0.13, order * 0.012)
		task.delay(orderDelay, function()
			if not row.Parent then return end
			tween(row, 0.22, { Position = UDim2.new(0, 0, 0, row.Position.Y.Offset), BackgroundTransparency = 0 })
			for _, child in ipairs(row:GetDescendants()) do
				if child:IsA("TextLabel") or child:IsA("TextButton") then tween(child, 0.18, { TextTransparency = 0 }) end
			end
		end)
	end

	local function renderEmpty(titleText, bodyText, order)
		local box = Components.Card(content, { Size = UDim2.new(1, -4, 0, 104), BackgroundColor3 = T.Surface2, StrokeTransparency = 0.72 })
		box.LayoutOrder = order or 2
		local symbol = create("Frame", { Size = UDim2.new(0, 34, 0, 34), Position = UDim2.new(0, 16, 0.5, -17), BackgroundColor3 = T.Surface3, BorderSizePixel = 0, Parent = box }, { corner(10), stroke(T.BorderSoft, 0.78, 1) })
		label(symbol, "—", UDim2.fromScale(1,1), FONT.Bold, T.Faint, UDim2.new(), 14).TextXAlignment = Enum.TextXAlignment.Center
		label(box, titleText, UDim2.new(1, -72, 0, 19), FONT.Bold, T.Text, UDim2.new(0, 62, 0, 27), 12)
		label(box, bodyText, UDim2.new(1, -72, 0, 18), FONT.Regular, T.Muted, UDim2.new(0, 62, 0, 51), 9)
	end

	local updateNav
	local renderCurrent
	local function renderHome(model)
		clearContent()
		local total, available, enabled = 0, 0, 0
		local enabledList = {}
		for _, info in ipairs(registry:List({ Type = "Feature", IncludeHidden = false })) do
			if NavigationView.FeatureVisible(model or navigationModel(), info) then
				total += 1; if info.Availability == "Available" then available += 1 end
				if info.Enabled then enabled += 1; enabledList[#enabledList + 1] = info end
			end
		end
		HomeDashboard.Build(content, { Jk = jk, Theme = T, Navigation = model, WidthOffset = -4, StartOrder = 1, Navigate = function(target) self._selected = target; self._filter = ""; if search.Text ~= "" then search.Text = "" end; jk.State:Set("runtime.ui.page", "Category:" .. target); renderCurrent(); updateNav() end })

		local interfaceCard = Components.Card(content, { Size = UDim2.new(1, -4, 0, self._compact and 132 or 108), BackgroundColor3 = T.Surface2, StrokeTransparency = 0.72 })
		interfaceCard.LayoutOrder = 12
		label(interfaceCard, "INTERFACE", UDim2.new(0,90,0,16), FONT.Bold, T.Faint, UDim2.new(0,14,0,9), 9)
		label(interfaceCard, "UI scale", UDim2.new(0,110,0,18), FONT.Medium, T.Text, UDim2.new(0,14,0,28), 11)
		local scaleValue = label(interfaceCard, string.format("%d%%", math.floor(self._userScale*100+0.5)), UDim2.new(0,46,0,18), FONT.Bold, T.Accent, UDim2.new(1,-158,0,9), 10); scaleValue.TextXAlignment = Enum.TextXAlignment.Right
		local host = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 124, 0, 24), Position = UDim2.new(1, -142, 0, 38), Parent = interfaceCard })
		local scaleMaximum = self._maxSizingUnlocked and 135 or 108
		local scaleControl = Components.Slider(host, { Value = self._userScale*100, Minimum = 82, Maximum = scaleMaximum, Step = 1, Width = 124, Height = 24, UserInputService = jk.Services.UserInputService, OnChanged = function(value)
			self._userScale = math.clamp(value/100, 0.82, scaleMaximum); scaleValue.Text = string.format("%d%%", math.floor(value+0.5)); updateScale()
		end }, self._rowScope)
		local reset = Components.IconButton(interfaceCard, { Icon = "Reset", TextSize = 9, Size = UDim2.new(0, 28, 0, 28), BackgroundColor3 = T.Surface3, OnClick = function() self._userScale=1; scaleControl.SetValue(100,true); scaleValue.Text="100%"; updateScale() end }, self._rowScope)
		reset.AnchorPoint=Vector2.new(1,0); reset.Position=UDim2.new(1,-14,0,8)
		if self._compact then host.Position=UDim2.new(0,14,0,62); host.Size=UDim2.new(0,124,0,24); scaleValue.Position=UDim2.new(0,150,0,9); scaleValue.AnchorPoint=Vector2.new(0,0) end
		local maxSizingButton = Components.Button({
			Name = "ModernMaxSizingToggle",
			Size = UDim2.new(1, -28, 0, 24),
			Position = UDim2.new(0, 14, 0, self._compact and 98 or 76),
			Text = self._maxSizingUnlocked and "✓  Unlock maximum sizing  ·  ON" or "＋  Unlock maximum sizing",
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = self._maxSizingUnlocked and T.Accent or T.Muted,
			BackgroundColor3 = T.Surface3,
			Parent = interfaceCard,
		}, function()
			self._maxSizingUnlocked = not self._maxSizingUnlocked
			jk.State:Set("settings.ui.modernMaxSizing", self._maxSizingUnlocked)
			if not self._maxSizingUnlocked then self._userScale = math.min(self._userScale, 1.08) end
			updateScale()
			renderCurrent()
		end, self._rowScope)

		local heading = Components.Section(content, { Title = "ACTIVE FEATURES", Description = enabled > 0 and "Currently running modules." or "Nothing is currently enabled.", Size = UDim2.new(1,-4,0,40) }); heading.LayoutOrder = 13
		if enabled > 0 then
			for index, info in ipairs(enabledList) do renderFeatureRow(info, index + 13) end
		else
			renderEmpty("NOTHING ENABLED", "Enable a feature from a category to see it here.", 14)
		end
	end

	local function renderSearch(model)
		clearContent()
		local heading = Components.Section(content, { Title = "SEARCH RESULTS", Description = "Matches across visible feature categories.", Size = UDim2.new(1, -4, 0, 40) }); heading.LayoutOrder = 1
		local count = 0
		for _, info in ipairs(registry:List({ Type = "Feature", IncludeHidden = false })) do
			if matches(info, model) then count += 1; renderFeatureRow(info, count + 1) end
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
		local heading = Components.Section(content, { Title = (section and section.Name) or category or "GENERAL", Description = "Features available in this category.", Size = UDim2.new(1,-4,0,40) }); heading.LayoutOrder=1
		local count=0
		for _, info in ipairs(list) do if matches(info, model) then count+=1; renderFeatureRow(info,count+1) end end
		if count==0 then renderEmpty(self._filter~="" and "NO MATCHES" or "NO FEATURES", self._filter~="" and "Try another search term." or "This category has no features yet.") end
		if category == "Keybinds" and self._filter == "" then KeybindPanel.Render(content, jk, T, self._rowScope) end
	end

	local function renderSettings()
		clearContent()
		SettingsPanel.Render(content, jk, T, self._rowScope)
	end

	renderCurrent = function()
		local model = navigationModel()
		local resolved, fellBack = NavigationView.ResolvePage(model, encodedPage(self._selected))
		if fellBack then
			self._selected = "Home"
			jk.State:Set("runtime.ui.page", "Home")
		else
			self._selected = resolved
		end
		if self._filter~="" then renderSearch(model)
		elseif self._selected=="Home" then renderHome(model)
		elseif self._selected=="Settings" then renderSettings()
		else renderList(self._selected, model) end
	end

	updateNav = function()
		for key, button in pairs(self._buttons) do
			local active = key == self._selected
			tween(button, 0.12, { BackgroundColor3 = active and T.Surface3 or T.Surface2 })
			local iconRef = self._navIcons[key]
			if iconRef then
				local loaded = AssetResolver.Apply(iconRef.Image, iconPath(iconRef.Name, active), 0, IconRegistry.Tint(T, active))
				iconRef.Image.Visible = loaded
				if iconRef.Label then tween(iconRef.Label, 0.12, { TextColor3 = active and T.Text or T.Muted }) end
			end
			local indicator = button:FindFirstChild("Indicator")
			if indicator then tween(indicator, 0.14, { Size = UDim2.new(0, active and 20 or 0, 0, 2) }) end
		end
	end
	local function buildNav()
		for _, child in ipairs(nav:GetChildren()) do if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then child:Destroy() end end
		table.clear(self._buttons)
		table.clear(self._navIcons)
		local model = navigationModel()
		local function add(name, target, order)
			target = target or name
			local width = math.clamp(string.len(name) * 6.1 + 40, 92, 148)
			local button = Components.Button({Name="Nav_"..target, Size=UDim2.new(0,width,0,38), Text="", TextSize=9, TextXAlignment=Enum.TextXAlignment.Center, TextColor3=T.Muted, BackgroundColor3=T.Surface2, Parent=nav}, nil, scope)
			button.LayoutOrder=order; button.ZIndex=42
			local iconName = iconNameFor(name, target)
			-- The icon owns a fixed left gutter; the label is centered on the button's
			-- actual center (not the remaining right-hand area). Button width scales
			-- with the label, so centered text stays clear of the icon at normal sizes.
			local icon = create("ImageLabel", { Name="NavigationIcon", BackgroundTransparency=1, BorderSizePixel=0, Image="", AnchorPoint=Vector2.new(0,0.5), Size=UDim2.fromOffset(13,13), Position=UDim2.new(0,9,0.5,0), ScaleType=Enum.ScaleType.Fit, ZIndex=44, Parent=button })
			local loaded = AssetResolver.Apply(icon, iconPath(iconName, false), 0, IconRegistry.Tint(T, false))
			icon.Visible = loaded
			local navText = create("TextLabel", { Name="NavigationLabel", BackgroundTransparency=1, BorderSizePixel=0, Text=name, Font=FONT.Regular, TextSize=9, TextColor3=T.Muted, TextXAlignment=Enum.TextXAlignment.Center, TextYAlignment=Enum.TextYAlignment.Center, TextTruncate=Enum.TextTruncate.AtEnd, Position=UDim2.new(0,0,0,0), Size=UDim2.new(1,0,1,0), ZIndex=43, Parent=button })
			self._navIcons[target] = { Image=icon, Name=iconName, Label=navText }
			local indicator=create("Frame",{Name="Indicator",AnchorPoint=Vector2.new(0.5,1),Position=UDim2.new(0.5,0,1,-4),Size=UDim2.new(0,0,0,2),BackgroundColor3=T.Accent,BorderSizePixel=0,ZIndex=43,Parent=button},{corner(R.Pill)})
			self._buttons[target]=button
			connect(scope, button.Activated, function() if self._selected==target and self._filter=="" and target~="Supported Games" then return end; self._selected=target; EffectManager.Get(jk):Pulse(button, T.Accent, scope); self._filter=string.lower(tostring(search.Text or "")):gsub("^%s+", ""):gsub("%s+$", ""); jk.State:Set("runtime.ui.page", encodedPage(target)); renderCurrent(); updateNav() end)
		end
		for index, entry in ipairs(NavigationView.Entries(model)) do
			local target = (entry.Kind == "category" or entry.Kind == "plugin") and (entry.Category or entry.Name) or entry.Name
			add(entry.DisplayName or entry.Name, target, index)
		end
		if not self._buttons[self._selected] then self._selected = "Home" end
		if self._selected == "Home" and encodedPage(self._selected) ~= jk.State:Get("runtime.ui.page") then jk.State:Set("runtime.ui.page", "Home") end
		updateNav()
	end

	connect(scope, search:GetPropertyChangedSignal("Text"), function() self._filter=string.lower(tostring(search.Text or "")):gsub("^%s+", ""):gsub("%s+$", ""); clearSearch.Visible=self._filter~=""; renderCurrent(); if self._filter~="" then updateNav() end end)
	connect(scope, clearSearch.Activated, function() search.Text=""; search:CaptureFocus() end)
	connect(scope, search.Focused, function() local s=searchHolder:FindFirstChildOfClass("UIStroke"); if s then tween(s,0.14,{Color=T.Accent,Transparency=0.22}) end; searchNative.SetColor(T.Accent) end)
	connect(scope, search.FocusLost, function() local s=searchHolder:FindFirstChildOfClass("UIStroke"); if s then tween(s,0.14,{Color=T.Border,Transparency=0.67}) end; searchNative.SetColor(T.Faint) end)
	connect(scope, clearSearch.MouseEnter, function() tween(clearSearch,0.10,{BackgroundTransparency=0,TextColor3=T.Text}) end)
	connect(scope, clearSearch.MouseLeave, function() tween(clearSearch,0.12,{BackgroundTransparency=1,TextColor3=T.Faint}) end)

	local unsubscribe = registry:OnChange(function(kind,name)
		if kind=="registered" then buildNav(); renderCurrent()
		elseif kind=="status" then if self._selected=="Home" and self._filter=="" then renderHome(navigationModel()) else refreshRow(name) end end
	end)
	scope:OnCleanup(unsubscribe)

	scope:OnCleanup(function()
		self._destroyed=true
		self._rowScope:Destroy()
		if gui.Parent then gui:Destroy() end
	end)

	gui.Parent=parent
	updateScale(); buildNav(); renderCurrent()

	-- Intro: workspace first, dock second. Tweens are tracked so an early SetVisible can cancel them cleanly.
	local function introTween(...)
		local running = tween(...)
		introTweens[#introTweens + 1] = running
		return running
	end
	surface.Position, surfaceShadow.Position = surfaceTucked(), shadowTucked()
	dock.Position, dockShadow.Position = dockOpenPos(76), dockOpenPos(80)
	surface.BackgroundTransparency, dock.BackgroundTransparency = 1, 1
	surfaceShadow.BackgroundTransparency, dockShadow.BackgroundTransparency = 1, 1
	local ss = surface:FindFirstChildOfClass("UIStroke"); local ds = dock:FindFirstChildOfClass("UIStroke")
	if ss then ss.Transparency = 1 end; if ds then ds.Transparency = 1 end
	status.BackgroundTransparency=1; statusDot.BackgroundTransparency=1; statusText.TextTransparency=1; searchHolder.BackgroundTransparency=1; search.TextTransparency=1; searchNative.SetTransparency(1); logo.BackgroundTransparency=1; logo.TextTransparency=1; logoRule.BackgroundTransparency=1
	local introSerial = self._serial
	local function introAlive() return introSerial == self._serial and not self._destroyed and not self._ready end
	task.defer(function()
		if not introAlive() then return end
		introTween(screenGlow, 0.55, { BackgroundTransparency = 0.988 })
		introTween(surface, 0.34, { Position = surfaceRest(), BackgroundTransparency = 0 })
		introTween(surfaceShadow, 0.34, { Position = shadowRest(), BackgroundTransparency = 0.70 })
		if ss then introTween(ss, 0.30, { Transparency = 0.34 }) end
		task.wait(0.05); if not introAlive() then return end
		introTween(eyebrowMark, 0.16, { Size = UDim2.new(0, 22, 0, 2), BackgroundTransparency = 0.12 }); introTween(eyebrow, 0.18, { TextTransparency = 0 }); introTween(title, 0.20, { TextTransparency = 0 }); introTween(subtitle, 0.20, { TextTransparency = 0 })
		task.wait(0.06); if not introAlive() then return end
		if status.Visible then introTween(status, 0.16, { BackgroundTransparency = 0 }); introTween(statusDot, 0.16, { BackgroundTransparency = 0 }); introTween(statusText, 0.16, { TextTransparency = 0 }) end
		introTween(searchHolder, 0.18, { BackgroundTransparency = 0 }); introTween(search, 0.18, { TextTransparency = 0 }); searchNative.FadeTo(0, 0.18)
		task.wait(0.05); if not introAlive() then return end
		introTween(logo, 0.18, { BackgroundTransparency = 0, TextTransparency = 0 }); if logoImage.Visible then introTween(logoImage, 0.18, { ImageTransparency = 0 }) end; introTween(logoRule, 0.18, { BackgroundTransparency = 0 })
		if ds then introTween(ds, 0.20, { Transparency = 0.32 }) end
		introTween(dock, 0.24, { Position = dockOpenPos(), BackgroundTransparency = 0 })
		introTween(dockShadow, 0.24, { Position = dockOpenPos(4), BackgroundTransparency = 0.62 })
	end)

	restoreShell = function()
		eyebrow.TextTransparency = 0; title.TextTransparency = 0; subtitle.TextTransparency = 0
		eyebrowMark.Size = UDim2.new(0, 22, 0, 2); eyebrowMark.BackgroundTransparency = 0.12
		searchHolder.BackgroundTransparency = 0; searchNative.SetTransparency(0); search.TextTransparency = 0
		logo.BackgroundTransparency = 0; logo.TextTransparency = 0; if logoImage.Visible then logoImage.ImageTransparency = 0 end; logoRule.BackgroundTransparency = 0
		status.BackgroundTransparency = 0; statusDot.BackgroundTransparency = 0; statusText.TextTransparency = 0
		dock.BackgroundTransparency = 0; dockShadow.BackgroundTransparency = 0.62
		screenGlow.BackgroundTransparency = 0.988
		if ds then ds.Transparency = 0.32 end
	end

	-- Fail-safe: an interrupted intro must never strand the shell transparent or the layout off-position.
	task.delay(0.95, function()
		if stale(introSerial) or self._ready or not gui.Parent then return end
		restoreShell()
		self._ready = true
		snap()
	end)

	return self
end

return Modern
