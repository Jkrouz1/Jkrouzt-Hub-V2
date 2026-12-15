-- UI/Styles/Classic: balanced, traditional window layout for Jkrouzt Hub V2.
-- Renderer owns presentation; feature execution and state remain in Registry/State.
local ctx = ...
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
local ClassicResizeMath = ctx.Require("Core/ClassicResizeMath")

local Classic = {}
Classic.__index = Classic

local T = {
	Background = Color3.fromRGB(17, 19, 23),
	Surface = Color3.fromRGB(25, 28, 34),
	Surface2 = Color3.fromRGB(31, 35, 42),
	Surface3 = Color3.fromRGB(40, 45, 54),
	Surface4 = Color3.fromRGB(49, 55, 66),
	Border = Color3.fromRGB(66, 74, 88),
	BorderSoft = Color3.fromRGB(52, 59, 71),
	Text = Color3.fromRGB(240, 243, 248),
	Muted = Color3.fromRGB(164, 172, 185),
	Faint = Color3.fromRGB(112, 121, 136),
	Accent = Color3.fromRGB(75, 151, 255),
	AccentStrong = Color3.fromRGB(48, 124, 235),
	AccentSoft = Color3.fromRGB(43, 82, 135),
	AccentWash = Color3.fromRGB(30, 54, 84),
	Success = Color3.fromRGB(104, 216, 150),
	Danger = Color3.fromRGB(238, 113, 118),
	Warning = Color3.fromRGB(236, 191, 109),
	White = Color3.fromRGB(255, 255, 255),
}
Classic.Theme = T
Classic.Version = "1.2.5"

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
local function connect(scope, signal, callback)
	if scope and signal then scope:Connect(signal, callback) end
end
local function tween(instance, duration, properties, easingStyle, easingDirection)
	local service = game:GetService("TweenService")
	local animation = service:Create(instance, TweenInfo.new(
		duration,
		easingStyle or Enum.EasingStyle.Quad,
		easingDirection or Enum.EasingDirection.Out
	), properties)
	animation:Play()
	return animation
end

local function highestDisplayOrder(parent)
	local highest = 0
	for _, child in ipairs(parent:GetChildren()) do
		if child:IsA("ScreenGui") then
			highest = math.max(highest, child.DisplayOrder)
		end
	end
	return highest
end

function Classic.new(env)
	local self = setmetatable({}, Classic)
	local jk, scope = env.Jkrouzt, env.Scope
	local registry = jk.Modules
	local function navigationModel() return NavigationView.Build(jk, "Classic") end
	local function encodedPage(name)
		return (name == "Home" or name == "Settings") and name or ("Category:" .. name)
	end
	local rendering = jk.Capabilities:Get("Rendering")
	local okParent, parent = rendering:Invoke("GetGuiParent")
	if not okParent or not parent then return nil, tostring(parent) end

	-- Keep the renderer's component theme local to this style and restore it on teardown.
	local previousTheme = Components.Theme
	Components.Theme = T

	local baseDisplayOrder = highestDisplayOrder(parent)
	local gui = create("ScreenGui", {
		Name = (jk.Config.UI.GuiName or "Jkrouzt") .. "ClassicWorkspace",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = baseDisplayOrder + 1,
		Enabled = true,
	})
	local controlGui = create("ScreenGui", {
		Name = (jk.Config.UI.GuiName or "Jkrouzt") .. "ClassicControl",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = baseDisplayOrder + 2,
		Enabled = true,
	})
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
		controlGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)
	-- The workspace may be disabled while hidden. Controls and notifications live on a separate,
	-- non-blocking layer so a closed window can still explain how to reopen itself.
	local root = create("Frame", { Name = "ClassicRoot", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Active = false, Parent = gui })
    local backgroundTexture = create("ImageLabel", { Name = "BackgroundTexture", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = 0.94, ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(384, 384), Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0), ZIndex = 0, Active = false, Parent = root })
    AssetResolver.Apply(backgroundTexture, "UI/Backgrounds/bg-grid.png", 0.94)
	local controlRoot = create("Frame", { Name = "ClassicControlRoot", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Active = false, Parent = controlGui })
	local shadow = create("Frame", { Name = "WindowShadow", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.82, 8, 0.78, 8), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.56, BorderSizePixel = 0, Parent = root }, { corner(10) })
	local shadowScale = create("UIScale", { Scale = 1, Parent = shadow })
	local window = create("Frame", { Name = "ClassicWindow", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.82, 0, 0.78, 0), BackgroundColor3 = T.Surface, BorderSizePixel = 0, Active = true, ClipsDescendants = true, Parent = root }, { corner(8), stroke(T.Border, 0.28, 1) })
	local panelTexture = create("ImageLabel", { Name = "PanelTexture", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = 0.76, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1,1), Position = UDim2.fromScale(0,0), ZIndex = 1, Active = false, Parent = window })
	AssetResolver.Apply(panelTexture, "UI/Effects/panel-mesh-overlay.png", 0.62)
	-- Drifting constellation ambience: same parent and layer as the panel texture, created before the content, owned by this renderer's scope.
	Constellation.Mount(panelTexture.Parent, jk, T, scope, { ZIndex = panelTexture.ZIndex })
	local sizeConstraintMin = Vector2.new(330, 280)
	local sizeConstraintMax = Vector2.new(920, 680)
	local sizeConstraint = create("UISizeConstraint", { MinSize = sizeConstraintMin, MaxSize = sizeConstraintMax, Parent = window })
	local function setTransitionConstraint(active)
		-- UISizeConstraint has no Enabled property. Relax its limits during the morph,
		-- then restore the normal window bounds once the transition completes.
		if active then
			sizeConstraint.MinSize = Vector2.new(0, 0)
			sizeConstraint.MaxSize = Vector2.new(10000, 10000)
		else
			sizeConstraint.MinSize = sizeConstraintMin
			sizeConstraint.MaxSize = sizeConstraintMax
		end
	end
	local windowScale = create("UIScale", { Scale = 1, Parent = window })
	local expandedSize = window.Size
	local function shadowSize(size)
		return UDim2.new(size.X.Scale, size.X.Offset + 8, size.Y.Scale, size.Y.Offset + 8)
	end
	local defaultPosition = window.Position
	-- Restores the resting window geometry. A motion cancelled mid-flight (e.g. Hide during minimize)
	-- would otherwise leave the collapsed size/corners and relaxed size limits behind.
	local function settleWindow()
		setTransitionConstraint(false)
		window.Size, shadow.Size = expandedSize, shadowSize(expandedSize)
		window.BackgroundColor3, window.BackgroundTransparency = T.Surface, 0
		local windowCorner = window:FindFirstChildOfClass("UICorner")
		local shadowCorner = shadow:FindFirstChildOfClass("UICorner")
		if windowCorner then windowCorner.CornerRadius = UDim.new(0, 8) end
		if shadowCorner then shadowCorner.CornerRadius = UDim.new(0, 10) end
		windowScale.Scale, shadowScale.Scale = 1, 1
	end
	local titlebar = create("Frame", { Name = "Titlebar", Size = UDim2.new(1, 0, 0, 42), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Parent = window })
	local dragRegion = create("TextButton", { Name = "DragRegion", Position = UDim2.new(0, 38, 0, 2), Size = UDim2.new(1, -150, 1, -4), BackgroundTransparency = 1, BorderSizePixel = 0, Text = "", AutoButtonColor = false, Active = true, Selectable = false, ZIndex = 1, Parent = titlebar })
	local topAccent = create("Frame", { Name = "AccentLine", Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Parent = titlebar })
	local logo = create("Frame", { Name = "LogoMark", Position = UDim2.new(0, 13, 0, 11), Size = UDim2.new(0, 20, 0, 20), BackgroundColor3 = T.AccentWash, BorderSizePixel = 0, Parent = titlebar }, { corner(5), stroke(T.Accent, 0.35, 1) })
	local logoText = label(logo, "J", UDim2.fromScale(1, 1), FONT.Bold, T.Accent, UDim2.new(), 12); logoText.TextXAlignment = Enum.TextXAlignment.Center
	local logoImage = create("ImageLabel", { Name = "BrandImage", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1,-4,1,-4), Position = UDim2.fromOffset(2,2), Image = "", ScaleType = Enum.ScaleType.Fit, ZIndex = 3, Parent = logo })
	if AssetResolver.Apply(logoImage, "Branding/jk-mark.png", 0) then logoText.Visible = false else logoImage.Visible = false end
	local title = label(titlebar, "JKROUZT HUB", UDim2.new(0.6, -48, 1, 0), FONT.Bold, T.Text, UDim2.new(0, 41, 0, 0), 12)
	local version = label(titlebar, "V2  /  CLASSIC", UDim2.new(0, 90, 1, 0), FONT.Medium, T.Faint, UDim2.new(1, -166, 0, 0), 9)
	version.TextXAlignment = Enum.TextXAlignment.Right
	local minimize = Components.IconButton(titlebar, { Name = "Minimize", Icon = "—", Size = UDim2.new(0, 30, 0, 28), BackgroundColor3 = T.Surface3, TextColor3 = T.Muted, OnClick = function() self:SetMinimized(not self._minimized) end }, scope)
	minimize.Position = UDim2.new(1, -72, 0, 7)
	local close = Components.IconButton(titlebar, { Name = "Close", Icon = "×", Size = UDim2.new(0, 30, 0, 28), BackgroundColor3 = T.Surface3, TextColor3 = T.Muted, OnClick = function() self:SetVisible(false) end }, scope)
	close.Position = UDim2.new(1, -37, 0, 7)
	close.Text = ""
	Icon.Create(close, { Name = "CloseIcon", Kind = "close", Size = 13, Color = T.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = close.ZIndex + 1 })

	local body = create("Frame", { Name = "Body", Position = UDim2.new(0, 0, 0, 42), Size = UDim2.new(1, 0, 1, -42), BackgroundTransparency = 1, BorderSizePixel = 0, Parent = window })
	local sidebar = create("Frame", { Name = "Sidebar", Size = UDim2.new(0, 166, 1, 0), BackgroundColor3 = T.Background, BorderSizePixel = 0, ClipsDescendants = true, Parent = body })
	create("Frame", { Name = "SidebarDivider", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = T.BorderSoft, BackgroundTransparency = 0.2, BorderSizePixel = 0, Parent = sidebar })
	local sidebarHeading = label(sidebar, "WORKSPACE", UDim2.new(1, -52, 0, 16), FONT.Bold, T.Faint, UDim2.new(0, 12, 0, 15), 8)
	local drawerClose = Components.IconButton(sidebar, { Name = "CloseDrawer", Icon = "×", IconKind = "close", Size = UDim2.fromOffset(26, 26), BackgroundColor3 = T.Surface3, TextColor3 = T.Muted, OnClick = function() self:SetDrawerOpen(false) end }, scope)
	drawerClose.Position = UDim2.new(1, -34, 0, 9)
	local nav = create("ScrollingFrame", { Name = "Navigation", Position = UDim2.new(0, 8, 0, 39), Size = UDim2.new(1, -16, 1, -50), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2, ScrollBarImageColor3 = T.Faint, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, Parent = sidebar }, { create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }), create("UIPadding", { PaddingBottom = UDim.new(0, 8) }) })
	local contentArea = create("Frame", { Name = "Workspace", Position = UDim2.new(0, 167, 0, 0), Size = UDim2.new(1, -167, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0, Parent = body })
	local drawerOpen = Components.IconButton(contentArea, { Name = "OpenDrawer", Icon = "M", IconKind = "menu", Size = UDim2.fromOffset(28, 28), BackgroundColor3 = T.Surface2, TextColor3 = T.Muted, OnClick = function() self:SetDrawerOpen(true) end }, scope)
	drawerOpen.Position = UDim2.fromOffset(8, 8)
	drawerOpen.Visible = false
	local pageHeader = create("Frame", { Name = "PageHeader", Position = UDim2.new(0, 42, 0, 14), Size = UDim2.new(1, -62, 0, 58), BackgroundTransparency = 1, Parent = contentArea })
	local pageTitle = label(pageHeader, "Home", UDim2.new(1, -4, 0, 24), FONT.Bold, T.Text, UDim2.new(), 17)
	local pageSubtitle = label(pageHeader, "Your runtime, at a glance.", UDim2.new(1, -4, 0, 20), FONT.Regular, T.Muted, UDim2.new(0, 0, 0, 27), 10)
	local searchHolder = create("Frame", { Name = "SearchHolder", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 180, 0, 29), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Parent = pageHeader }, { corner(5), stroke(T.Border, 0.52, 1) })
	Icon.Create(searchHolder, { Name = "SearchIcon", Kind = "search", Size = 14, Color = T.Accent, Position = UDim2.new(0, 8, 0.5, -7), ZIndex = 20 })
	local search = create("TextBox", { Name = "Search", Position = UDim2.new(0, 27, 0, 0), Size = UDim2.new(1, -34, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0, Text = "", PlaceholderText = "Search features...", ClearTextOnFocus = false, TextColor3 = T.Text, PlaceholderColor3 = T.Faint, Font = FONT.Regular, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, Parent = searchHolder })
	local divider = create("Frame", { Name = "HeaderDivider", Position = UDim2.new(0, 20, 0, 81), Size = UDim2.new(1, -40, 0, 1), BackgroundColor3 = T.BorderSoft, BorderSizePixel = 0, Parent = contentArea })
	local content = create("ScrollingFrame", { Name = "Content", Position = UDim2.new(0, 20, 0, 94), Size = UDim2.new(1, -40, 1, -110), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = T.Faint, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, Parent = contentArea }, { create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }), create("UIPadding", { PaddingBottom = UDim.new(0, 10) }) })
	-- Classic header collapse mirrors Modern, but preserves the current page title and search control.
	local headerCollapsed = false
	local HEADER_HANDLE_LIFT = 8 -- handle top = divider - 8, so its 28px body centres 6px below the divider
	local headerExpandedHeight = 81
	local headerCompactHeight = 42
	local headerHandle = create("TextButton", {
		-- The grip sits centred in the 12px gap just under the divider (divider + 6) in BOTH states. The old
		-- 40px target was centred on the divider when expanded but landed 14px below it (over the first
		-- cards) when collapsed, which is what made the indicator look misplaced.
		Name = "HeaderCollapseHandle", Position = UDim2.new(0, 20, 0, 81 - HEADER_HANDLE_LIFT),
		-- Full-divider invisible hit target (28px tall); the visible grip remains the same restrained 34x3 mark.
		Size = UDim2.new(1, -40, 0, 28), BackgroundTransparency = 1, BorderSizePixel = 0,
		Text = "", AutoButtonColor = false, Active = true, Selectable = false, ZIndex = 30, Parent = contentArea,
	})
	local headerGrip = create("Frame", { Name = "HeaderCollapseGrip", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(34, 3), BackgroundColor3 = T.Faint, BackgroundTransparency = 0.22, BorderSizePixel = 0, ZIndex = 31, Parent = headerHandle }, { corner(4) })
	local headerTweens = {}
	local headerTransitionId = 0
	local function cancelHeaderTweens()
		for _, activeTween in ipairs(headerTweens) do
			pcall(function() activeTween:Cancel() end)
		end
		table.clear(headerTweens)
	end
	local function setHeaderCollapsed(nextValue, animateChange)
		nextValue = nextValue == true
		if headerCollapsed == nextValue then return end
		headerCollapsed = nextValue
		local targetDivider = nextValue and 46 or 81
		local targetContentY = nextValue and 58 or 94
		local targetContentHeight = nextValue and -74 or -110
		pcall(function() if nextValue then search:ReleaseFocus() end end)
		headerTransitionId += 1
		local transitionId = headerTransitionId
		pageSubtitle.Visible = true
		searchHolder.Visible = true
		local goals = {
			{ Instance = pageHeader, Properties = { Size = UDim2.new(1, -62, 0, nextValue and headerCompactHeight or 58) } },
			{ Instance = divider, Properties = { Position = UDim2.new(0, 20, 0, targetDivider) } },
			{ Instance = content, Properties = { Position = UDim2.new(0, 20, 0, targetContentY), Size = UDim2.new(1, -40, 1, targetContentHeight) } },
			{ Instance = headerHandle, Properties = { Position = UDim2.new(0, 20, 0, targetDivider - HEADER_HANDLE_LIFT) } },
			{ Instance = pageSubtitle, Properties = { TextTransparency = nextValue and 1 or 0 } },
			{ Instance = pageTitle, Properties = {
				Position = nextValue and UDim2.new(0, 0, 0, 3) or UDim2.new(0, 0, 0, 0),
				Size = nextValue and UDim2.new(1, -190, 0, 24) or UDim2.new(1, -4, 0, 24),
			} },
		}
		cancelHeaderTweens()
		if animateChange ~= false then
			local TweenService = game:GetService("TweenService")
			local info = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			for _, goal in ipairs(goals) do
				local activeTween = TweenService:Create(goal.Instance, info, goal.Properties)
				headerTweens[#headerTweens + 1] = activeTween
				activeTween:Play()
			end
			task.delay(0.30, function()
				if self._destroyed or headerTransitionId ~= transitionId or not headerCollapsed then return end
				pageSubtitle.Visible = false
				searchHolder.Visible = true
			end)
		else
			for _, goal in ipairs(goals) do
				for property, value in pairs(goal.Properties) do goal.Instance[property] = value end
			end
			pageSubtitle.Visible = not nextValue
			searchHolder.Visible = true
		end
		contentArea:SetAttribute("HeaderCollapsed", nextValue)
	end

	local headerUIS = jk.Services.UserInputService
	local headerPointer, headerPointerType, headerMoveInput = nil, nil, nil
	local headerStartY, headerSwipeConsumed = nil, false
	local function clearHeaderGesture()
		headerPointer, headerPointerType, headerMoveInput, headerStartY = nil, nil, nil, nil
	end
	connect(scope, headerHandle.InputBegan, function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
			if headerPointer then return end
			headerPointer, headerPointerType = input, kind
			headerStartY = input.Position.Y
			headerSwipeConsumed = false
		end
	end)
	connect(scope, headerHandle.InputChanged, function(input)
		if headerPointerType == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch then
			headerMoveInput = input
		elseif headerPointerType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement then
			headerMoveInput = input
		end
	end)
	if headerUIS then
		connect(scope, headerUIS.InputChanged, function(input)
			if not headerPointer or not headerMoveInput or input ~= headerMoveInput then return end
			local deltaY = input.Position.Y - headerStartY
			if math.abs(deltaY) >= 12 then
				headerSwipeConsumed = true
				setHeaderCollapsed(deltaY < 0, true)
			end
		end)
		connect(scope, headerUIS.InputEnded, function(input)
			if headerPointerType == Enum.UserInputType.Touch and input == headerPointer then
				clearHeaderGesture()
			elseif headerPointerType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1 then
				clearHeaderGesture()
			end
		end)
	end
	connect(scope, headerHandle.Activated, function()
		if headerSwipeConsumed then
			task.delay(0.18, function() headerSwipeConsumed = false end)
			return
		end
		setHeaderCollapsed(not headerCollapsed, true)
	end)
	local footer = label(sidebar, "READY  •  JKH V2", UDim2.new(1, -20, 0, 16), FONT.Medium, T.Faint, UDim2.new(0, 12, 1, -22), 8)

	-- Mouse/touch resize handle: adjusts the entire Classic window, never the inner drawer/header.
	local resizeHandle = create("TextButton", {
		Name = "ResizeHandle", AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -3, 1, -3), Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1, BorderSizePixel = 0, Text = "",
		TextColor3 = T.Faint, TextSize = 13, Font = FONT.Bold,
		AutoButtonColor = false, Active = true, ZIndex = 80, Parent = window,
	})
	local resizeGlyph = create("Frame", {
		Name = "ResizeGrip", AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -5, 1, -5), Size = UDim2.fromOffset(10, 10),
		BackgroundTransparency = 1, BorderSizePixel = 0, Active = false, ZIndex = 79, Parent = window,
	})
	for index = 1, 3 do
		create("Frame", {
			Name = "GripLine" .. index, AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -((index - 1) * 3), 1, -1),
			Size = UDim2.fromOffset(index * 3, 1), Rotation = -45,
			BackgroundColor3 = T.Faint, BackgroundTransparency = 0.15,
			BorderSizePixel = 0, Active = false, ZIndex = 80, Parent = resizeGlyph,
		})
	end
	local resizePointer, resizePointerType = nil, nil
	local resizeTopLeft, resizeGrabOffset = nil, nil
	local function stopResize()
		resizePointer, resizePointerType = nil, nil
		resizeTopLeft, resizeGrabOffset = nil, nil
	end

	-- Restore the page across style switches (runtime-only state, same contract as Modern and Mobile).
	local restored, pageFallback = NavigationView.ResolvePage(navigationModel(), jk.State:Get("runtime.ui.page"))
	if pageFallback then jk.State:Set("runtime.ui.page", "Home") end
	self.Gui, self.NotificationGui, self.ControlGui = gui, controlGui, controlGui
	self.Root, self.Surface, self.Content, self.Search, self.Theme = root, window, content, search, T
	self._scope, self._hidden, self._minimized, self._selected, self._filter = scope, false, false, restored, ""
	self._motionId, self._motionTweens, self._transitioning, self._destroyed = 0, {}, false, false
	self._expandedSize, self._defaultPosition, self._expandedPosition = expandedSize, defaultPosition, defaultPosition
	self._windowScale, self._shadowScale, self._launcher = windowScale, shadowScale, nil
	self._navButtons, self._rows = {}, {}
	self._rowScopes = {}

	local function clearContent()
		for _, rowScope in ipairs(self._rowScopes) do rowScope:Cleanup() end
		table.clear(self._rowScopes)
		table.clear(self._rows)
		for _, child in ipairs(content:GetChildren()) do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then child:Destroy() end
		end
	end
	local function matches(info, model)
		if not NavigationView.FeatureVisible(model or navigationModel(), info) then return false end
		local haystack = string.lower((info.Name or "") .. " " .. (info.Description or "") .. " " .. (info.Category or ""))
		return self._filter == "" or string.find(haystack, self._filter, 1, true) ~= nil
	end
	local function makeRowScope()
		local Lifecycle = ctx.Require("Core/Lifecycle")
		local rowScope = Lifecycle.Scope.new("Classic/Row", jk.Log)
		table.insert(self._rowScopes, rowScope)
		return rowScope
	end
	local CONTROL_METRICS = {
		Height = 28, MaxInline = 160, Slider = 112, Dropdown = 112, Keybind = 90, Button = 112, TextInput = 140,
		Number = 90, Stepper = 108, Segment = 50, ColorPicker = 96, Progress = 112, StatusWidth = 96,
		Toggle = 48, ToggleHeight = 26, ButtonTextSize = 10, Readout = 38,
	}
	local PLACEMENT = {
		BaseHeight = 66, HeaderHeight = 52, PadX = 13, PadRight = 12, InlineRight = 12, InlineYOffset = 0,
		InlinePad = 10, StackGap = 4, StackBottom = 10, TitleInset = 190,
	}

	local function renderFeature(info, order)
		if info.Name == "Admin" and type(info.UI) == "table" and info.UI.Control == "AdminCenter" then
			local AdminCenter = ctx.Require("Admin/UI/EmbeddedCenter")
			AdminCenter.Mount(content, jk, makeRowScope(), T, order)
			return
		end
		local rowScope = makeRowScope()
		local available = info.Availability == "Available"
		local card = Components.Card(content, { Name = "Feature_" .. info.Name, Size = UDim2.new(1, -2, 0, 66), BackgroundColor3 = T.Surface2, StrokeTransparency = 0.62, Radius = 5 })
		card.LayoutOrder = order
		local stateBar = create("Frame", { Name = "StateBar", Position = UDim2.new(0, 0, 0, 8), Size = UDim2.new(0, info.Enabled and 3 or 0, 0, 50), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Parent = card }, { corner(3) })
		local featureIcon = create("ImageLabel", { Name = "FeatureIcon", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromOffset(22, 22), Position = UDim2.new(0, 12, 0, 22), Image = "", ScaleType = Enum.ScaleType.Fit, Parent = card })
        local iconName = IconRegistry.ForFeature(info.Name, info.Category)
        if not AssetResolver.Apply(featureIcon, IconRegistry.Path(iconName, info.Enabled), 0, IconRegistry.Tint(T, info.Enabled)) then featureIcon.Visible = false end
		local nameLabel = label(card, info.Name, UDim2.new(1, -190, 0, 20), FONT.Medium, T.Text, UDim2.new(0, 42, 0, 10), 12)
		local descLabel = label(card, available and (info.Description or "") or (info.Reason or "Unavailable"), UDim2.new(1, -190, 0, 18), FONT.Regular, available and T.Muted or T.Warning, UDim2.new(0, 42, 0, 32), 9)
		descLabel.TextTruncate = Enum.TextTruncate.AtEnd
		local control, controlType = Controls.Render({
			Info = info,
			Parent = card,
			Scope = rowScope,
			Jkrouzt = jk,
			Registry = registry,
			Available = available,
			Metrics = CONTROL_METRICS,
		})
		local placement = {}
		for key, value in pairs(PLACEMENT) do placement[key] = value end
		placement.Title, placement.Description = nameLabel, descLabel
		Controls.Place(control, card, placement)
		self._rows[info.Name] = { Frame = card, Control = control, ControlType = controlType, StateBar = stateBar, Description = descLabel, Icon = featureIcon, IconName = iconName }
	end
	local function renderEmpty(titleText, detail)
		local card = Components.Card(content, { Size = UDim2.new(1, -2, 0, 84), BackgroundColor3 = T.Surface2, StrokeTransparency = 0.7, Radius = 5 })
		card.LayoutOrder = 2
		label(card, titleText, UDim2.new(1, -24, 0, 18), FONT.Bold, T.Text, UDim2.new(0, 12, 0, 13), 11)
		label(card, detail, UDim2.new(1, -24, 0, 30), FONT.Regular, T.Muted, UDim2.new(0, 12, 0, 36), 9).TextWrapped = true
	end
	local updateNav
	local renderCurrent
	local function renderHome(model)
		local all = registry:List({ Type = "Feature", IncludeHidden = false })
		local visible, enabled, unavailable = 0, 0, 0
		for _, info in ipairs(all) do
			if NavigationView.FeatureVisible(model, info) then
				visible += 1
				if info.Enabled then enabled += 1 end
				if info.Availability ~= "Available" then unavailable += 1 end
			end
		end
		local categories = #NavigationView.Categories(model)
		HomeDashboard.Build(content, { Jk = jk, Theme = T, Navigation = model, WidthOffset = -2, StartOrder = 1, Navigate = function(target) self._selected = target; self._filter = ""; if search.Text ~= "" then search.Text = "" end; jk.State:Set("runtime.ui.page", "Category:" .. target); renderCurrent(); updateNav() end })

		local section = Components.Section(content, { Title = "GETTING STARTED", Description = "Choose a section from the sidebar to explore its features.", Size = UDim2.new(1, -2, 0, 38) })
		section.LayoutOrder = 13
		local guide = Components.Card(content, { Name = "NavigationGuide", Size = UDim2.new(1, -2, 0, 76), BackgroundColor3 = T.Surface, StrokeTransparency = 0.7, Radius = 5 })
		guide.LayoutOrder = 14
		label(guide, "BROWSE BY CATEGORY", UDim2.new(1, -24, 0, 17), FONT.Bold, T.Text, UDim2.new(0, 12, 0, 12), 10)
		label(guide, string.format("%d %s available in the navigation. Use search to find a feature by name, description, or category.", categories, categories == 1 and "category is" or "categories are"), UDim2.new(1, -24, 0, 34), FONT.Regular, T.Muted, UDim2.new(0, 12, 0, 34), 9).TextWrapped = true
	end

	local function renderSettings()
		clearContent()
		SettingsPanel.Render(content, jk, T, makeRowScope())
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
		clearContent()
		if self._selected == "Settings" and self._filter == "" then
			pageTitle.Text = "Settings"
			pageSubtitle.Text = "Customize the hub experience."
			renderSettings()
			return
		end
		if self._selected == "Home" and self._filter == "" then
			pageTitle.Text = "Home"
			pageSubtitle.Text = "Your runtime, at a glance."
			renderHome(model)
			return
		end
		local selectedSection = NavigationView.Category(model, self._selected)
		if self._selected == "Supported Games" and self._filter == "" then
			pageTitle.Text = "Supported Games"
			pageSubtitle.Text = "Game integrations, compatibility, features, and destinations."
			SupportedGamesPanel.Render(content, jk, T, { ZIndex = 1 })
			return
		end
		if self._selected == "Script Center" and self._filter == "" then
			pageTitle.Text = "Script Center"
			pageSubtitle.Text = "Curated scripts, organized utilities, and external discovery."
			ScriptCenterPanel.Render(content, jk, T, { Rerender = function() renderCurrent() end })
			return
		end
		if selectedSection and selectedSection.Kind == "plugin" and self._filter == "" then
			pageTitle.Text = selectedSection.Name
			pageSubtitle.Text = selectedSection.Description or "Plugin section"
			PluginPage.Render(content, jk, T, scope, selectedSection.Id)
			return
		end
		local list = {}
		for _, info in ipairs(registry:List({ Type = "Feature", IncludeHidden = false })) do
			local categoryMatches = self._selected == "Home" or info.Category == self._selected
			if categoryMatches and matches(info, model) then list[#list + 1] = info end
		end
		table.sort(list, function(a, b) return tostring(a.Name) < tostring(b.Name) end)
		pageTitle.Text = self._filter ~= "" and "Search results" or ((selectedSection and selectedSection.Name) or self._selected)
		pageSubtitle.Text = self._filter ~= "" and "Matching features across the current hub." or "Features in this category."
		if #list == 0 then
			renderEmpty(self._filter ~= "" and "NO MATCHES" or "NOTHING HERE YET", self._filter ~= "" and "Try another search term." or "No visible features are registered in this section yet.")
		else
			for index, info in ipairs(list) do renderFeature(info, index) end
		end
		if self._selected == "Keybinds" and self._filter == "" then KeybindPanel.Render(content, jk, T, makeRowScope()) end
	end
	updateNav = function()
		for name, button in pairs(self._navButtons) do
			local selected = name == self._selected and self._filter == ""
			button.BackgroundColor3 = selected and T.AccentWash or T.Background
			button.TextColor3 = selected and T.Accent or T.Muted
			local indicator = button:FindFirstChild("Indicator")
			if indicator then indicator.Visible = selected end
		end
	end
	local function buildNav()
		for _, child in ipairs(nav:GetChildren()) do if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then child:Destroy() end end
		table.clear(self._navButtons)
		local model = navigationModel()
		local function add(name, target, order)
			target = target or name
			local button = Components.Button({ Name = "Nav_" .. tostring(target), Size = UDim2.new(1, 0, 0, 34), Text = "     " .. tostring(name), TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, TextColor3 = T.Muted, BackgroundColor3 = T.Background, CornerRadius = 5, StrokeTransparency = 1, Parent = nav }, nil, scope)
			button.LayoutOrder = order
            local navIcon = create("ImageLabel", { Name = "NavigationIcon", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", AnchorPoint = Vector2.new(1, 0.5), Size = UDim2.fromOffset(14, 14), Position = UDim2.new(1, -10, 0.5, 0), ScaleType = Enum.ScaleType.Fit, Parent = button })
            if not AssetResolver.Apply(navIcon, IconRegistry.Path(IconRegistry.ForCategory(target), false), 0, IconRegistry.Tint(T, false)) then navIcon.Visible = false end
			local indicator = create("Frame", { Name = "Indicator", Position = UDim2.new(0, 0, 0, 5), Size = UDim2.new(0, 3, 1, -10), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Visible = false, Parent = button }, { corner(3) })
			self._navButtons[target] = button
			connect(scope, button.Activated, function() self._selected = target; EffectManager.Get(jk):Pulse(button, T.Accent, scope); self._filter = string.lower(search.Text or ""); jk.State:Set("runtime.ui.page", encodedPage(target)); updateNav(); renderCurrent() end)
		end
		for index, entry in ipairs(NavigationView.Entries(model)) do
			local target = (entry.Kind == "category" or entry.Kind == "plugin") and (entry.Category or entry.Name) or entry.Name
			add(entry.DisplayName or entry.Name, target, index)
		end
		if not self._navButtons[self._selected] then self._selected = "Home" end
		if self._selected == "Home" and jk.State:Get("runtime.ui.page") ~= "Home" then jk.State:Set("runtime.ui.page", "Home") end
		updateNav()
	end

	connect(scope, search:GetPropertyChangedSignal("Text"), function() self._filter = string.lower(search.Text or ""); renderCurrent(); updateNav() end)
	local unsubscribe = registry:OnChange(function(kind, name)
		if kind == "registered" then buildNav(); renderCurrent()
		elseif kind == "status" then
			local row = self._rows[name]
			local latest = registry:Describe(name)
			if row and latest then
				if row.ControlType == "Toggle" and row.Control.RegistryBound and row.Control.SetValue then row.Control.SetValue(latest.Enabled, true) end
				row.StateBar.BackgroundColor3 = latest.Enabled and T.Accent or T.BorderSoft
				row.StateBar.Size = UDim2.new(0, latest.Enabled and 3 or 0, 0, 50)
                if row.Icon then AssetResolver.Apply(row.Icon, IconRegistry.Path(row.IconName, latest.Enabled), 0, IconRegistry.Tint(T, latest.Enabled)) end
				row.Description.Text = latest.Availability == "Available" and (latest.Description or "") or (latest.Reason or "Unavailable")
			end
		end
	end)
	scope:OnCleanup(unsubscribe)
	-- A compact, independent launcher is the destination of the minimize animation.
	local launcher = Components.Button({
		Name = "ClassicRestoreLauncher",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
		Size = UDim2.new(0, 24, 0, 112),
		Text = "J\n\n›",
		TextSize = 13,
		Font = FONT.Bold,
		TextColor3 = T.Accent,
		BackgroundColor3 = T.Surface2,
		HoverColor = T.Surface3,
		CornerRadius = 7,
		StrokeColor = T.Accent,
		StrokeTransparency = 0.24,
		Visible = false,
		ZIndex = 250,
		Parent = controlRoot,
	}, function()
		self:SetMinimized(false)
	end, scope)
	self._launcher = launcher

	local function cancelMotion()
		self._motionId += 1
		for _, running in ipairs(self._motionTweens) do
			pcall(function() running:Cancel() end)
		end
		table.clear(self._motionTweens)
		self._transitioning = false
		return self._motionId
	end
	local function animate(instance, duration, properties, easingStyle, easingDirection)
		local running = tween(instance, duration, properties, easingStyle, easingDirection)
		table.insert(self._motionTweens, running)
		return running
	end
	local function notify(titleText, bodyText, actionText, actionCallback, duration)
		local publicUI = jk.UI
		if publicUI and type(publicUI.Notify) == "function" then
			return publicUI:Notify(titleText, bodyText, "Info", duration or 6, {
				ActionText = actionText,
				OnAction = actionCallback,
			})
		end
		return nil
	end

	scope:OnCleanup(function()
		self._destroyed = true
		cancelMotion()
		if self._drawerTween then pcall(function() self._drawerTween:Cancel() end) end
		if self._drawerContentTween then pcall(function() self._drawerContentTween:Cancel() end) end
		for _, rowScope in ipairs(self._rowScopes) do rowScope:Destroy() end
		table.clear(self._rowScopes)
		Components.Theme = previousTheme
		if gui.Parent then gui:Destroy() end
		if controlGui.Parent then controlGui:Destroy() end
	end)

	gui.Parent = parent
	controlGui.Parent = parent
	buildNav()
	renderCurrent()

	self._drawerOpen = true
	self._drawerTween = nil
	function self:SetDrawerOpen(open)
		open = open == true
		if self._destroyed or self._drawerOpen == open then return end
		self._drawerOpen = open
		if self._drawerTween then pcall(function() self._drawerTween:Cancel() end) end
		if self._drawerContentTween then pcall(function() self._drawerContentTween:Cancel() end) end
		local width = open and 166 or 0
		local targetPosition = UDim2.new(0, open and 167 or 0, 0, 0)
		local targetSize = UDim2.new(1, open and -167 or 0, 1, 0)
		drawerOpen.Visible = not open
		drawerClose.Active = open
		self._drawerTween = tween(sidebar, 0.22, { Size = UDim2.new(0, width, 1, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		self._drawerContentTween = tween(contentArea, 0.22, { Position = targetPosition, Size = targetSize }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	end
	if root.AbsoluteSize.X > 0 and root.AbsoluteSize.X < 620 then self:SetDrawerOpen(false) end
	scope:Connect(root:GetPropertyChangedSignal("AbsoluteSize"), function()
		if root.AbsoluteSize.X > 0 and root.AbsoluteSize.X < 520 and self._drawerOpen then self:SetDrawerOpen(false) end
	end)

	function self:SetMinimized(minimized)
		minimized = minimized == true
		if self._destroyed or self._hidden then return end
		if self._minimized == minimized and not self._transitioning then return end

		local wasTransitioning = self._transitioning
		local restoreFromCollapsed = not minimized and (not gui.Enabled or not window.Visible)
		local motionId = cancelMotion()
		self._transitioning = true
		local center = UDim2.fromScale(0.5, 0.5)
		local launcherPosition = launcher.Position
		local collapsedSize = UDim2.new(0, 24, 0, 112)
		local windowCorner = window:FindFirstChildOfClass("UICorner")
		local shadowCorner = shadow:FindFirstChildOfClass("UICorner")

		if minimized then
			if not wasTransitioning then self._expandedPosition = window.Position end
			pcall(function() search:ReleaseFocus() end)
			self._minimized = true
			launcher.Visible = true
			gui.Enabled = true
			window.Visible, shadow.Visible = true, true
			window.Size, shadow.Size = expandedSize, shadowSize(expandedSize)
			setTransitionConstraint(true)
			minimize.Text = "+"

			-- The window transforms into the actual left-side launcher: it narrows, rounds,
			-- and travels to the launcher's position instead of shrinking in place.
			animate(window, 0.32, {
				Position = launcherPosition,
				Size = collapsedSize,
				BackgroundColor3 = T.Surface2,
				BackgroundTransparency = 0,
			}, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
			animate(shadow, 0.28, {
				Position = launcherPosition,
				Size = UDim2.new(0, 28, 0, 116),
				BackgroundTransparency = 1,
			}, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
			if windowCorner then animate(windowCorner, 0.32, { CornerRadius = UDim.new(0, 7) }, Enum.EasingStyle.Quint, Enum.EasingDirection.In) end
			if shadowCorner then animate(shadowCorner, 0.28, { CornerRadius = UDim.new(0, 7) }, Enum.EasingStyle.Quint, Enum.EasingDirection.In) end
			animate(windowScale, 0.32, { Scale = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
			animate(shadowScale, 0.28, { Scale = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)

			task.delay(0.35, function()
				if self._destroyed or self._motionId ~= motionId or not self._minimized then return end
				window.Visible, shadow.Visible = false, false
				gui.Enabled = false
				window.Size, shadow.Size = expandedSize, shadowSize(expandedSize)
				window.Position, shadow.Position = center, center
				window.BackgroundColor3, window.BackgroundTransparency = T.Surface, 0
				if windowCorner then windowCorner.CornerRadius = UDim.new(0, 8) end
				if shadowCorner then shadowCorner.CornerRadius = UDim.new(0, 10) end
				setTransitionConstraint(false)
				self._transitioning = false
			end)
		else
			self._minimized = false
			launcher.Visible = false
			gui.Enabled = true
			window.Visible, shadow.Visible = true, true
			setTransitionConstraint(true)
			local targetPosition = self._expandedPosition or self._defaultPosition
			if restoreFromCollapsed then
				window.Position, shadow.Position = launcherPosition, launcherPosition
				window.Size, shadow.Size = collapsedSize, UDim2.new(0, 28, 0, 116)
				window.BackgroundColor3, window.BackgroundTransparency = T.Surface2, 0
				if windowCorner then windowCorner.CornerRadius = UDim.new(0, 7) end
				if shadowCorner then shadowCorner.CornerRadius = UDim.new(0, 7) end
			end
			minimize.Text = "—"
			animate(window, 0.34, {
				Position = targetPosition,
				Size = expandedSize,
				BackgroundColor3 = T.Surface,
				BackgroundTransparency = 0,
			}, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			animate(shadow, 0.30, {
				Position = targetPosition,
				Size = shadowSize(expandedSize),
				BackgroundTransparency = 0.56,
			}, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			if windowCorner then animate(windowCorner, 0.34, { CornerRadius = UDim.new(0, 8) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out) end
			if shadowCorner then animate(shadowCorner, 0.30, { CornerRadius = UDim.new(0, 10) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out) end
			task.delay(0.37, function()
				if self._destroyed or self._motionId ~= motionId or self._minimized then return end
				window.Position, shadow.Position = targetPosition, targetPosition
				window.Size, shadow.Size = expandedSize, shadowSize(expandedSize)
				window.BackgroundColor3, window.BackgroundTransparency = T.Surface, 0
				if windowCorner then windowCorner.CornerRadius = UDim.new(0, 8) end
				if shadowCorner then shadowCorner.CornerRadius = UDim.new(0, 10) end
				setTransitionConstraint(false)
				self._transitioning = false
			end)
		end
	end

	function self:SetVisible(visible, options)
		visible = visible == true
		local silent = options == true or (type(options) == "table" and options.Silent == true)
		if self._destroyed then return end
		if visible then
			if self._minimized then
				self:SetMinimized(false)
				return
			end
			if not self._hidden then return end
			local hiddenToast = self._hiddenToast
			self._hiddenToast = nil
			if hiddenToast and type(hiddenToast.Dismiss) == "function" then pcall(function() hiddenToast:Dismiss() end) end
			cancelMotion()
			settleWindow()
			self._hidden = false
			self._minimized = false
			minimize.Text = "—"
			launcher.Visible = false
			controlGui.Enabled = true
			gui.Enabled = true
			window.Visible, shadow.Visible, body.Visible = true, true, true
			window.Position = self._expandedPosition or self._defaultPosition
			shadow.Position = window.Position
			windowScale.Scale, shadowScale.Scale = 0.94, 0.94
			window.BackgroundTransparency, shadow.BackgroundTransparency = 0.04, 0.72
			local motionId = self._motionId
			self._transitioning = true
			animate(windowScale, 0.18, { Scale = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
			animate(shadowScale, 0.18, { Scale = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
			animate(window, 0.18, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
			animate(shadow, 0.18, { BackgroundTransparency = 0.56 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
			task.delay(0.21, function()
				if self._destroyed or self._motionId ~= motionId then return end
				self._transitioning = false
			end)
		else
			if self._hidden then return end
			cancelMotion()
			settleWindow()
			self._hidden = true
			self._minimized = false
			launcher.Visible = false
			pcall(function() search:ReleaseFocus() end)
			window.Visible, shadow.Visible = true, true
			-- Short, compact close: the window settles slightly back and fades, then the gui is disabled.
			-- cancelMotion() above bumped the motion id, so a Show during this motion cancels the disable.
			local closeId = self._motionId
			self._transitioning = true
			animate(windowScale, 0.16, { Scale = 0.95 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
			animate(shadowScale, 0.16, { Scale = 0.95 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
			animate(window, 0.16, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
			animate(shadow, 0.16, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
			task.delay(0.18, function()
				if self._destroyed or self._motionId ~= closeId then return end
				self._transitioning = false
				gui.Enabled = false
				windowScale.Scale, shadowScale.Scale = 1, 1
			end)
			if not silent then
				local keyName = tostring((jk.Config.UI and jk.Config.UI.ToggleKey) or "RightShift")
				self._hiddenToast = notify("Classic hidden", "Press " .. keyName .. " or use Reopen to bring Jkrouzt back.", "Reopen", function()
					self:SetVisible(true, { Silent = true })
				end, 7)
			end
		end
	end

	function self:IsVisible() return not self._hidden end
	function self:Toggle()
		if self._hidden then
			self:SetVisible(true)
		elseif self._minimized then
			self:SetMinimized(false)
		else
			self:SetVisible(false)
		end
	end

	-- Pointer-driven window movement and resizing. Both mouse and touch use the same
	-- ownership rules; resizing keeps the original top-left corner fixed while the
	-- bottom-right corner follows the active pointer (including its initial grab offset).
	local uis = jk.Services.UserInputService
	local dragPointer, dragPointerType, dragMoveInput = nil, nil, nil
	local dragStartX, dragStartY, startCenterX, startCenterY, dragArmed = nil, nil, nil, nil, false
	local function stopDrag()
		dragPointer, dragPointerType, dragMoveInput = nil, nil, nil
		dragStartX, dragStartY, startCenterX, startCenterY, dragArmed = nil, nil, nil, nil, false
	end
	connect(scope, dragRegion.InputBegan, function(input)
		if self._hidden or self._minimized or self._transitioning or resizePointer then return end
		local inputType = input.UserInputType
		if inputType == Enum.UserInputType.MouseButton1 or inputType == Enum.UserInputType.Touch then
			if dragPointer then return end
			dragPointer, dragPointerType = input, inputType
			dragStartX, dragStartY = input.Position.X, input.Position.Y
			local rootPosition = root.AbsolutePosition
			local windowCenter = window.AbsolutePosition + (window.AbsoluteSize * 0.5)
			startCenterX = windowCenter.X - rootPosition.X
			startCenterY = windowCenter.Y - rootPosition.Y
			dragArmed = false
		end
	end)
	connect(scope, dragRegion.InputChanged, function(input)
		if dragPointerType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement then
			dragMoveInput = input
		elseif dragPointerType == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch then
			dragMoveInput = input
		end
	end)

	connect(scope, resizeHandle.InputBegan, function(input)
		if self._hidden or self._minimized or self._transitioning or dragPointer or resizePointer then return end
		local inputType = input.UserInputType
		if inputType ~= Enum.UserInputType.MouseButton1 and inputType ~= Enum.UserInputType.Touch then return end
		local rootPosition = root.AbsolutePosition
		local windowTopLeft = window.AbsolutePosition
		local windowBottomRight = windowTopLeft + window.AbsoluteSize
		local pointerLocal = input.Position - rootPosition
		resizePointer, resizePointerType = input, inputType
		resizeTopLeft = windowTopLeft - rootPosition
		-- Keep the exact point grabbed on the handle under the pointer. This avoids
		-- a jump when the user starts a touch gesture away from the visual corner.
		resizeGrabOffset = pointerLocal - (windowBottomRight - rootPosition)
	end)

	if uis then
		connect(scope, uis.InputChanged, function(input)
			if self._hidden or self._minimized or self._transitioning then
				stopDrag()
				stopResize()
				return
			end

			local isResizeMove = resizePointer ~= nil and (
				(resizePointerType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)
				or (resizePointerType == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch and input == resizePointer)
			)
			if isResizeMove then
				local rootPosition = root.AbsolutePosition
				local pointerLocal = input.Position - rootPosition
				local viewport = root.AbsoluteSize
				local width, height, centerX, centerY = ClassicResizeMath.Calculate(
					pointerLocal.X, pointerLocal.Y,
					resizeGrabOffset.X, resizeGrabOffset.Y,
					resizeTopLeft.X, resizeTopLeft.Y,
					viewport.X, viewport.Y,
					330, 280, 920, 680, 16
				)
				expandedSize = UDim2.fromOffset(width, height)
				local center = UDim2.fromOffset(centerX, centerY)
				window.Size, window.Position = expandedSize, center
				shadow.Size, shadow.Position = UDim2.fromOffset(width + 8, height + 8), center
				self._expandedSize, self._expandedPosition = expandedSize, center
				return
			end

			local isOwnedMovement = dragPointer ~= nil and dragMoveInput ~= nil and input == dragMoveInput
			if isOwnedMovement then
				local deltaX = input.Position.X - dragStartX
				local deltaY = input.Position.Y - dragStartY
				local threshold = 3
				if not dragArmed and math.sqrt(deltaX * deltaX + deltaY * deltaY) < threshold then return end
				dragArmed = true
				local viewport = gui.AbsoluteSize
				local rootPosition = root.AbsolutePosition
				local width, height = window.AbsoluteSize.X, window.AbsoluteSize.Y
				local visible = 48
				local minX, maxX = visible - width * 0.5, viewport.X - visible + width * 0.5
				local minY, maxY = visible - height * 0.5, viewport.Y - visible + height * 0.5
				local centerX = math.clamp(startCenterX + deltaX, minX, maxX)
				local centerY = math.clamp(startCenterY + deltaY, minY, maxY)
				window.Position = UDim2.fromOffset(centerX, centerY)
				shadow.Position = window.Position
				self._expandedPosition = window.Position
			end
		end)
		connect(scope, uis.InputEnded, function(input)
			if dragPointerType == Enum.UserInputType.Touch and input == dragPointer then
				stopDrag()
			elseif dragPointerType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1 then
				stopDrag()
			end
			if resizePointerType == Enum.UserInputType.Touch and input == resizePointer then
				stopResize()
			elseif resizePointerType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1 then
				stopResize()
			end
		end)
	end
	-- Initialization animation: the window settles in with a restrained scale + fade, matching the open motion.
	do
		local initId = cancelMotion()
		self._transitioning = true
		windowScale.Scale, shadowScale.Scale = 0.94, 0.94
		window.BackgroundTransparency, shadow.BackgroundTransparency = 1, 1
		animate(windowScale, 0.2, { Scale = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		animate(shadowScale, 0.2, { Scale = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		animate(window, 0.2, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		animate(shadow, 0.2, { BackgroundTransparency = 0.56 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		task.delay(0.24, function()
			if self._destroyed or self._motionId ~= initId then return end
			self._transitioning = false
		end)
	end
	return self
end

return Classic

