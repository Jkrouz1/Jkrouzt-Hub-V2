-- UI/Styles/Mobile: touch-first Jkrouzt Mobile renderer.
-- A persistent movable J anchors spatial open/close motion; focused pages preserve progressive disclosure.
-- Appearance switching is presented here while the shared Interface controller owns renderer replacement.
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

local Mobile = {}
Mobile.__index = Mobile

local T = {}
for key, value in pairs(Components.DefaultTheme or Components.Theme) do
	T[key] = value
end
Mobile.Theme = T
Mobile.Version = "1.1.1"
-- Toasts must outlive the workspace (which is disabled while closed): Interface mounts them on NotificationGui.
Mobile.Notifications = { Placement = "Top" }

local FONT = Components.Font
local R = Components.Radius

local function create(className, props, children)
	return Components.New(className, props, children)
end

local function corner(radius)
	return Components.Corner(radius)
end

local function stroke(color, transparency, thickness)
	return Components.Stroke(color, transparency, thickness)
end

local function label(parent, text, size, font, color, position, textSize)
	return Components.Label({
		Parent = parent,
		Text = text,
		Size = size,
		Font = font or FONT.Regular,
		TextColor3 = color or T.Text,
		Position = position or UDim2.new(),
		TextSize = textSize or 13,
	})
end

local function tween(instance, duration, properties, easing, direction)
	local service = game:GetService("TweenService")
	local info = TweenInfo.new(
		duration,
		easing or Enum.EasingStyle.Quint,
		direction or Enum.EasingDirection.Out
	)
	local animation = service:Create(instance, info, properties)
	animation:Play()
	return animation
end

local function connect(scope, signal, callback)
	if scope and signal then
		scope:Connect(signal, callback)
	end
end

local function isPointer(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

function Mobile.new(env)
	local self = setmetatable({}, Mobile)
	Components.Theme = T -- applied at construction so a style switch never inherits another renderer's tokens
	local jk, scope = env.Jkrouzt, env.Scope
	local registry = jk.Modules
	local function navigationModel() return NavigationView.Build(jk, "Mobile") end
	local rendering = jk.Capabilities:Get("Rendering")
	local ok, parent = rendering:Invoke("GetGuiParent")
	if not ok or not parent then
		return nil, tostring(parent)
	end

	-- Executor overlays (including Delta's own UI) can use DisplayOrder values
	-- well above ordinary Roblox GUI defaults. Resolve the current top order first,
	-- then place the workspace above existing overlays and the persistent J above it.
	-- The control layer remains input-transparent except for the J button itself.
	local function highestDisplayOrder(container)
		local highest = 109
		local function inspect(instance)
			if instance and instance:IsA("ScreenGui") then
				local okOrder, order = pcall(function()
					return instance.DisplayOrder
				end)
				if okOrder and type(order) == "number" then
					highest = math.max(highest, order)
				end
			end
		end
		inspect(container)
		local okChildren, children = pcall(function()
			return container:GetChildren()
		end)
		if okChildren and children then
			for _, child in ipairs(children) do
				inspect(child)
			end
		end
		return highest
	end
	local topDisplayOrder = highestDisplayOrder(parent)
	local workspaceDisplayOrder = topDisplayOrder + 1
	local controlDisplayOrder = topDisplayOrder + 2

	local gui = create("ScreenGui", {
		Name = (jk.Config.UI.GuiName or "Jkrouzt") .. "MobileWorkspace",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = workspaceDisplayOrder,
		Enabled = false,
	})
	local controlGui = create("ScreenGui", {
		Name = (jk.Config.UI.GuiName or "Jkrouzt") .. "MobileControl",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = controlDisplayOrder,
		Enabled = true,
	})
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
		controlGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)

	-- The workspace and floating J live on separate layers.
	-- When the workspace is closed, its ScreenGui is disabled completely so it cannot intercept game input.
	local root = create("Frame", {
		Name = "MobileRoot",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Active = false,
		Parent = gui,
	})
    local backgroundTexture = create("ImageLabel", { Name = "BackgroundTexture", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = 0.94, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0), ZIndex = 0, Active = false, Parent = root })
    AssetResolver.Apply(backgroundTexture, "UI/Backgrounds/bg-particles.png", 0.94)
	local controlRoot = create("Frame", {
		Name = "MobileControlRoot",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Active = false,
		Parent = controlGui,
	})

	local dim = create("Frame", {
		Name = "WorkspaceDim",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Active = false,
		ZIndex = 40,
		Parent = root,
	})

	local surfaceShadow = create("Frame", {
		Name = "WorkspaceShadow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(300, 250),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 45,
		Parent = root,
	}, { corner(18) })

	local surface = create("Frame", {
		Name = "MobileWorkspace",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(300, 250),
		BackgroundColor3 = T.Surface,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ClipsDescendants = true,
		ZIndex = 50,
		Parent = root,
	}, { corner(18), stroke(T.Border, 0.35, 1) })

	local panelTexture = create("ImageLabel", { Name = "PanelTexture", BackgroundTransparency = 1, BorderSizePixel = 0,
		Image = "", ImageTransparency = 0.78, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1,1),
		Position = UDim2.fromScale(0,0), ZIndex = 51, Active = false, Selectable = false, Parent = surface })
	AssetResolver.Apply(panelTexture, "UI/Effects/panel-mesh-overlay.png", 0.58)
	-- Drifting constellation ambience: same parent and layer as the panel texture, created before the content, owned by this renderer's scope.
	Constellation.Mount(panelTexture.Parent, jk, T, scope, { ZIndex = panelTexture.ZIndex })

	local contentScope = Lifecycle.Scope.new("Mobile/Content", jk.Log)
	local header = create("Frame", {
		Name = "Header",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 10),
		Size = UDim2.new(1, -24, 0, 58),
		ZIndex = 58,
		Parent = surface,
	})

	local backButton = Components.IconButton(header, {
		Name = "Back",
		Icon = "‹",
		Size = UDim2.fromOffset(40, 40),
		TextSize = 22,
		BackgroundColor3 = T.Surface3,
		OnClick = function()
			self:_goBack()
		end,
	}, scope)
	backButton.Visible = false
	backButton.ZIndex = 60

	local brandMark = create("Frame", {
		Name = "BrandMark",
		Size = UDim2.fromOffset(34, 34),
		Position = UDim2.fromOffset(1, 3),
		BackgroundColor3 = T.Surface3,
		BorderSizePixel = 0,
		ZIndex = 60,
		Parent = header,
	}, { corner(10), stroke(T.Border, 0.56, 1) })
	local brandText = label(brandMark, "J", UDim2.fromScale(1, 1), FONT.Bold, T.Accent, UDim2.new(), 13)
	brandText.TextXAlignment = Enum.TextXAlignment.Center
	local brandImage = create("ImageLabel", { Name = "BrandImage", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1,-6,1,-6), Position = UDim2.fromOffset(3,3), Image = "", ScaleType = Enum.ScaleType.Fit, ZIndex = 61, Parent = brandMark })
	if AssetResolver.Apply(brandImage, "Branding/jk-mark.png", 0) then brandText.Visible = false else brandImage.Visible = false end

	local title = label(header, "JKROUZT", UDim2.new(1, -144, 0, 18), FONT.Bold, T.Text, UDim2.fromOffset(44, 2), 14)
	local subtitle = label(header, "Mobile workspace", UDim2.new(1, -144, 0, 14), FONT.Regular, T.Muted, UDim2.fromOffset(44, 20), 10)

	local searchButton = Components.IconButton(header, {
		Name = "SearchButton",
		Icon = "S",
		IconKind = "search",
		IconSize = 18,
		Size = UDim2.fromOffset(40, 40),
		TextSize = 17,
		BackgroundColor3 = T.Surface3,
		OnClick = function()
			self._searchMode = not self._searchMode
			self:_updateHeader()
			self:_renderCurrent()
		end,
	}, scope)
	searchButton.AnchorPoint = Vector2.new(1, 0)
	searchButton.Position = UDim2.new(1, -46, 0, 0)
	searchButton.ZIndex = 60

	local closeButton = Components.IconButton(header, {
		Name = "Close",
		Icon = "×",
		Size = UDim2.fromOffset(40, 40),
		TextSize = 17,
		BackgroundColor3 = T.Surface3,
		OnClick = function()
			self:SetVisible(false)
		end,
	}, scope)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, 0, 0, 0)
	closeButton.ZIndex = 60
	closeButton.Text = ""
	Icon.Create(closeButton, { Name = "CloseIcon", Kind = "close", Size = 16, Color = T.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = closeButton.ZIndex + 1 })

	local searchHolder = create("Frame", {
		Name = "SearchHolder",
		Visible = false,
		BackgroundColor3 = T.Surface2,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 48),
		Size = UDim2.new(1, 0, 0, 36),
		ZIndex = 62,
		Parent = header,
	}, { corner(9), stroke(T.Border, 0.60, 1) })
	Icon.Create(searchHolder, { Name = "SearchIcon", Kind = "search", Size = 14, Color = T.Faint, Position = UDim2.fromOffset(15, 11), ZIndex = 64 })
	local search = create("TextBox", {
		Name = "Search",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		Text = "",
		PlaceholderText = "Search features",
		PlaceholderColor3 = T.Faint,
		TextColor3 = T.Text,
		TextSize = 11,
		Font = FONT.Regular,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, -42, 1, 0),
		Position = UDim2.fromOffset(34, 0),
		ZIndex = 63,
		Parent = searchHolder,
	})

	local function clearSearchText()
		self._silent = true
		search.Text = ""
		self._silent = false
		self._filter = ""
	end

	local content = create("ScrollingFrame", {
		Name = "Content",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(12, 74),
		Size = UDim2.new(1, -24, 1, -86),
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = T.Faint,
		ScrollBarImageTransparency = 0.45,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ClipsDescendants = true,
		ZIndex = 56,
		Active = true,
		Parent = surface,
	}, {
		create("UIPadding", { PaddingBottom = UDim.new(0, 12) }),
		create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})

	-- Veil: surface-colored cover that hides the workspace body while the panel grows out of / shrinks into the J.
	-- It makes the body appear to fade in sync with the shape change, without CanvasGroup or per-text tweens.
	local veil = create("Frame", {
		Name = "Veil",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = T.Surface3,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		Visible = false,
		ZIndex = 70,
		Parent = surface,
	}, { corner(18) })

	-- Persistent floating J. It is deliberately independent from the workspace so it never vanishes during drag/open/close.
	local jShadow = create("Frame", {
		Name = "JShadow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(58, 58),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.70,
		BorderSizePixel = 0,
		ZIndex = 94,
		Parent = controlRoot,
	}, { corner(18) })

	local trail = {}
	for index = 1, 4 do
		trail[index] = create("Frame", {
			Name = "Trail_" .. tostring(index),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.fromOffset(50 - index * 2, 50 - index * 2),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.88 + index * 0.02,
			BorderSizePixel = 0,
			ZIndex = 95,
			Visible = false,
			Parent = controlRoot,
		}, { corner(16 - math.min(index, 6)) })
	end

	local jButton = create("TextButton", {
		Name = "FloatingJ",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(54, 54),
		BackgroundColor3 = T.Surface3,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "J",
		Font = FONT.Bold,
		TextSize = 16,
		TextColor3 = T.Text,
		Active = true,
		ZIndex = 100,
		Parent = controlRoot,
	}, { corner(17), stroke(T.Border, 0.35, 1) })
	local jAccent = create("Frame", {
		Name = "Accent",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.fromOffset(18, 2),
		BackgroundColor3 = T.Accent,
		BorderSizePixel = 0,
		ZIndex = 102,
		Parent = jButton,
	}, { corner(R.Pill) })

	self.Gui = gui
	self.NotificationGui = controlGui
	self.ControlGui = controlGui
	self.Root = root
	self.ControlRoot = controlRoot
	self.Surface = surface
	self.Opener = jButton
	self.Theme = T
	self.Content = content
	self._scope = scope
	self._contentScope = contentScope
	self._rows = {}
	self._searchMode = false
	self._filter = ""
	self._page = { Kind = "Home" }
	self._history = {}
	self._hidden = true
	self._destroyed = false
	self._busy = false
	self._userScale = 1
	self._transitionId = 0
	self._dirty = true
	self._silent = false
	self._geoDirty = false
	self._dragInput = nil
	self._geo = { W = 300, H = 250, X = 0, Y = 0 }
	self._jCenter = Vector2.new(0, 0)
	self._dragging = false
	self._dragMoved = false
	self._suppressTap = false
	self._lastTrailAt = 0
	self._trailPositions = {}
	self._dragStart = nil
	self._buttonStart = nil

	-- Restore the page across style switches (runtime-only state, never persisted to disk).
	local savedPage = jk.State:Get("runtime.ui.page")
	local restoredPage, pageFallback = NavigationView.ResolvePage(navigationModel(), savedPage)
	if restoredPage == "Settings" then
		self._page = { Kind = "Settings" }
		self._history = { { Kind = "Home" } }
	elseif restoredPage ~= "Home" then
		self._page = { Kind = "Category", Category = restoredPage }
		self._history = { { Kind = "Home" } }
	end
	if pageFallback then jk.State:Set("runtime.ui.page", "Home") end

	local savedX = tonumber(jk.State:Get("settings.ui.mobileButton.x"))
	local savedY = tonumber(jk.State:Get("settings.ui.mobileButton.y"))
	self._savedButtonX = math.clamp(savedX or 0.88, 0.08, 0.92)
	self._savedButtonY = math.clamp(savedY or 0.84, 0.12, 0.90)

	local function clampButton(position)
		local viewport = controlRoot.AbsoluteSize
		local half = jButton.AbsoluteSize.X * 0.5
		local margin = math.max(10, half)
		local x = math.clamp(position.X, margin, math.max(margin, viewport.X - margin))
		local y = math.clamp(position.Y, margin, math.max(margin, viewport.Y - margin))
		return Vector2.new(x, y)
	end

	local function currentButtonScreenCenter()
		local p = jButton.AbsolutePosition
		local s = jButton.AbsoluteSize
		return Vector2.new(p.X + s.X * 0.5, p.Y + s.Y * 0.5)
	end

	local function currentButtonCenter()
		local screen = currentButtonScreenCenter()
		local r = controlRoot.AbsolutePosition
		return Vector2.new(screen.X - r.X, screen.Y - r.Y)
	end

	local TRAIL_LIFE = 0.34
	local ghostSerial = {}
	for index, ghost in ipairs(trail) do
		ghostSerial[index] = 0
		ghost.BackgroundColor3 = T.Accent
	end

	local function setJSize(size, duration, style, direction)
		tween(jButton, duration, { Size = UDim2.fromOffset(size, size) }, style, direction)
		tween(jShadow, duration, { Size = UDim2.fromOffset(size + 4, size + 4) }, style, direction)
	end

	-- While the workspace is open and the J sits on top of it, soften the J so the controls beneath stay readable.
	local function refreshJOpacity()
		local dimmed = false
		if not self._hidden then
			local c, g = self._jCenter, self._geo
			dimmed = math.abs(c.X - g.X) < g.W * 0.5 + 27 and math.abs(c.Y - g.Y) < g.H * 0.5 + 27
		end
		local value = dimmed and 0.45 or 0
		tween(jButton, 0.16, { BackgroundTransparency = value, TextTransparency = value })
		tween(jAccent, 0.16, { BackgroundTransparency = value })
	end

	local function applyButtonPosition(center, save)
		center = clampButton(center)
		jButton.Position = UDim2.fromOffset(math.floor(center.X + 0.5), math.floor(center.Y + 0.5))
		jShadow.Position = jButton.Position + UDim2.fromOffset(0, 4)
		self._jCenter = center
		if save then
			-- Normalize against the control layer: it is always enabled, so its size is always live.
			local size = controlRoot.AbsoluteSize
			if size.X > 0 and size.Y > 0 then
				self._savedButtonX = math.clamp(center.X / size.X, 0.08, 0.92)
				self._savedButtonY = math.clamp(center.Y / size.Y, 0.12, 0.90)
				jk.State:Set("settings.ui.mobileButton.x", self._savedButtonX)
				jk.State:Set("settings.ui.mobileButton.y", self._savedButtonY)
			end
		end
	end

	-- Each ghost fades by itself, so the trail never lingers while a finger rests.
	local function fadeGhost(index, duration)
		local ghost = trail[index]
		ghostSerial[index] += 1
		local serial = ghostSerial[index]
		tween(ghost, duration, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		task.delay(duration + 0.03, function()
			if ghostSerial[index] == serial then
				ghost.Visible = false
			end
		end)
	end

	local function updateTrail(center)
		local now = os.clock()
		if now - self._lastTrailAt < 0.03 then
			return
		end
		local previous = self._trailPositions[1]
		if previous and (center - previous).Magnitude < 3 then
			return
		end
		self._lastTrailAt = now
		table.insert(self._trailPositions, 1, center)
		while #self._trailPositions > #trail + 1 do
			table.remove(self._trailPositions)
		end
		for index, ghost in ipairs(trail) do
			local point = self._trailPositions[index + 1]
			if point then
				ghost.Position = UDim2.fromOffset(point.X, point.Y)
				ghost.Visible = true
				ghost.BackgroundTransparency = 0.80 + index * 0.03
				fadeGhost(index, TRAIL_LIFE - index * 0.03)
			end
		end
	end

	local function clearTrail()
		self._trailPositions = {}
		for index, ghost in ipairs(trail) do
			if ghost.Visible then
				fadeGhost(index, 0.14)
			end
		end
	end

	local function placeJFromSaved()
		if self._dragging then
			return
		end
		local viewport = controlRoot.AbsoluteSize
		if viewport.X <= 0 or viewport.Y <= 0 then
			return
		end
		applyButtonPosition(Vector2.new(viewport.X * self._savedButtonX, viewport.Y * self._savedButtonY), false)
		for index, ghost in ipairs(trail) do
			ghostSerial[index] += 1
			ghost.Visible = false
		end
		self._trailPositions = {}
	end

	local function updateGeometry()
		-- The control layer is always enabled, so it is the reliable source of viewport size (the workspace layer is disabled while closed).
		local viewport = controlRoot.AbsoluteSize
		if viewport.X <= 0 or viewport.Y <= 0 then
			return
		end
		local width = math.min(680, math.max(236, viewport.X - 20))
		local heightLimit = math.max(220, viewport.Y - 86)
		local height = math.min(620, math.max(220, math.floor(heightLimit * 0.90)))
		local centerY = math.max(10 + height * 0.5, math.min(viewport.Y - 10 - height * 0.5, viewport.Y * 0.50 - 2))
		if viewport.Y < 460 then
			height = math.max(190, viewport.Y - 72)
			centerY = viewport.Y * 0.50
		end
		self._geo.W = width
		self._geo.H = height
		self._geo.X = viewport.X * 0.50
		self._geo.Y = centerY
		if not self._hidden then
			if self._busy then
				self._geoDirty = true -- applied when the running transition settles
			else
				surface.Size = UDim2.fromOffset(width, height)
				surfaceShadow.Size = UDim2.fromOffset(width + 10, height + 10)
				surface.Position = UDim2.fromOffset(self._geo.X, self._geo.Y)
				surfaceShadow.Position = UDim2.fromOffset(self._geo.X, self._geo.Y + 5)
			end
		end
		placeJFromSaved()
		refreshJOpacity()
	end
	connect(scope, controlRoot:GetPropertyChangedSignal("AbsoluteSize"), updateGeometry)

	local function originPosition()
		local screen = currentButtonScreenCenter()
		local r = controlRoot.AbsolutePosition
		return UDim2.fromOffset(math.floor(screen.X - r.X + 0.5), math.floor(screen.Y - r.Y + 0.5))
	end

	local function originSize()
		local size = math.max(48, math.floor(jButton.AbsoluteSize.X * 0.88))
		return UDim2.fromOffset(size, size)
	end

	local function clearContent()
		self._contentScope:Cleanup()
		table.clear(self._rows)
		for _, child in ipairs(content:GetChildren()) do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
				child:Destroy()
			end
		end
	end

	local CONTROL_METRICS = {
		Height = 30, MaxInline = 132, Slider = 120, Dropdown = 124, Keybind = 82, Button = 104, TextInput = 132,
		Number = 88, Stepper = 108, Segment = 46, ColorPicker = 94, Progress = 120, StatusWidth = 94,
		Toggle = 56, ToggleHeight = 32, ButtonTextSize = 9, Readout = 38,
	}
	local PLACEMENT = {
		BaseHeight = 82, HeaderHeight = 66, PadX = 14, PadRight = 10, InlineRight = 10, InlineYOffset = 5,
		InlinePad = 12, StackGap = 4, StackBottom = 12, TitleInset = 178,
	}

	-- Control rendering lives in UI/Controls so Classic, Modern and Mobile share one implementation.
	local function renderControl(info, parent, available)
		return Controls.Render({
			Info = info,
			Parent = parent,
			Scope = self._contentScope,
			Jkrouzt = jk,
			Registry = registry,
			Available = available,
			Metrics = CONTROL_METRICS,
		})
	end

	local function refreshRow(name)
		local refs = self._rows[name]
		if not refs or not refs.Frame.Parent then
			return
		end
		local latest = registry:Describe(name)
		if not latest then
			return
		end
		local available = latest.Availability == "Available"
		refs.Description.Text = available and latest.Description or (latest.Reason or "Unavailable")
		refs.Description.TextColor3 = available and T.Muted or (latest.Availability == "Failed" and T.Danger or T.Warning)
		refs.Status.Text = string.upper(latest.Status or latest.Availability or "READY")
		refs.Status.TextColor3 = available and T.Faint or (latest.Availability == "Failed" and T.Danger or T.Warning)
        if refs.Icon then AssetResolver.Apply(refs.Icon, IconRegistry.Path(refs.IconName, latest.Enabled), 0, IconRegistry.Tint(T, latest.Enabled)) end
		if refs.ControlType == "Toggle" and refs.Control and refs.Control.RegistryBound and refs.Control.SetValue then
			refs.Control.SetValue(latest.Enabled, true)
		end
	end

	local function renderEmpty(titleText, bodyText)
		local box = Components.Card(content, {
			Size = UDim2.new(1, -4, 0, 104),
			BackgroundColor3 = T.Surface2,
			StrokeTransparency = 0.72,
		})
		local icon = create("Frame", {
			Size = UDim2.fromOffset(36, 36),
			Position = UDim2.fromOffset(14, 30),
			BackgroundColor3 = T.Surface3,
			BorderSizePixel = 0,
			Parent = box,
		}, { corner(10), stroke(T.BorderSoft, 0.78, 1) })
		local iconText = label(icon, "—", UDim2.fromScale(1, 1), FONT.Bold, T.Faint, UDim2.new(), 15)
		iconText.TextXAlignment = Enum.TextXAlignment.Center
		label(box, titleText, UDim2.new(1, -68, 0, 20), FONT.Bold, T.Text, UDim2.fromOffset(62, 24), 12)
		label(box, bodyText, UDim2.new(1, -68, 0, 30), FONT.Regular, T.Muted, UDim2.fromOffset(62, 47), 10)
	end

	local function renderFeatureRow(info, order)
		if info.Name == "Admin" and type(info.UI) == "table" and info.UI.Control == "AdminCenter" then
			local AdminCenter = ctx.Require("Admin/UI/EmbeddedCenter")
			AdminCenter.Mount(content, jk, self._contentScope, T, order)
			return
		end
		local available = info.Availability == "Available"
		local row = Components.Card(content, {
			Name = "Feature_" .. info.Name,
			Size = UDim2.new(1, -4, 0, 82),
			BackgroundColor3 = T.Surface2,
			StrokeTransparency = 0.68,
		})
		row.LayoutOrder = order
		local accent = create("Frame", {
			Name = "Accent",
			Size = UDim2.new(0, info.Enabled and 3 or 0, 0, 34),
			Position = UDim2.new(0, 0, 0.5, -17),
			BackgroundColor3 = T.Accent,
			BorderSizePixel = 0,
			Parent = row,
		}, { corner(R.Pill) })
        local featureIcon = create("ImageLabel", { Name = "FeatureIcon", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromOffset(22, 22), Position = UDim2.fromOffset(12, 12), Image = "", ScaleType = Enum.ScaleType.Fit, Parent = row })
        local iconName = IconRegistry.ForFeature(info.Name, info.Category)
        if not AssetResolver.Apply(featureIcon, IconRegistry.Path(iconName, info.Enabled), 0, IconRegistry.Tint(T, info.Enabled)) then featureIcon.Visible = false end
		local title = label(row, info.Name, UDim2.new(1, -178, 0, 19), FONT.Medium, T.Text, UDim2.fromOffset(42, 10), 13)
		local description = label(row, available and info.Description or (info.Reason or "Unavailable"), UDim2.new(1, -178, 0, 33), FONT.Regular, available and T.Muted or (info.Availability == "Failed" and T.Danger or T.Warning), UDim2.fromOffset(42, 32), 10)
		description.TextWrapped = true
		description.TextTruncate = Enum.TextTruncate.AtEnd
		local control, controlType = renderControl(info, row, available)
		local placement = {}
		for key, value in pairs(PLACEMENT) do placement[key] = value end
		placement.Title, placement.Description = title, description
		Controls.Place(control, row, placement)
		control.Root.ZIndex = 64
		-- Tall (stacked) rows keep the accent bar beside the header instead of floating mid-row.
		local function pinAccent()
			if row.Size.Y.Offset ~= PLACEMENT.BaseHeight then
				accent.Position = UDim2.new(0, 0, 0, PLACEMENT.BaseHeight / 2 - 17)
			end
		end
		pinAccent()
		local placed = control.OnHeightChanged
		control.OnHeightChanged = function(height)
			if placed then placed(height) end
			pinAccent()
		end
		local status = label(row, string.upper(info.Status or (available and controlType or info.Availability)), UDim2.new(0, 92, 0, 13), FONT.Bold, available and T.Faint or (info.Availability == "Failed" and T.Danger or T.Warning), UDim2.new(1, -104, 0, 6), 8)
		status.TextXAlignment = Enum.TextXAlignment.Right
		status.ZIndex = 64

		self._rows[info.Name] = {
			Frame = row,
			Accent = accent,
			Title = title,
			Description = description,
			Control = control,
			ControlType = controlType,
			Status = status,
            Icon = featureIcon,
            IconName = iconName,
		}

		row.BackgroundTransparency = 1
		for _, child in ipairs(row:GetDescendants()) do
			if child:IsA("TextLabel") or child:IsA("TextButton") then
				child.TextTransparency = 1
			end
		end
		local delayAmount = math.min(0.12, (order or 1) * 0.014)
		contentScope:Delay(delayAmount, function()
			if not row.Parent then
				return
			end
			tween(row, 0.20, { BackgroundTransparency = 0 })
			for _, child in ipairs(row:GetDescendants()) do
				if child:IsA("TextLabel") or child:IsA("TextButton") then
					tween(child, 0.16, { TextTransparency = 0 })
				end
			end
		end)
	end

	-- Same filter semantics as Modern: hidden/non-feature entries never match; the query is a plain,
	-- case-insensitive substring over name, description and category.
	local function matchesFilter(info, model)
		if not NavigationView.FeatureVisible(model or navigationModel(), info) then return false end
		local filter = self._filter or ""
		if filter == "" then
			return true
		end
		local haystack = string.lower(tostring(info.Name or "") .. " " .. tostring(info.Description or "") .. " " .. tostring(info.Category or ""))
		return string.find(haystack, filter, 1, true) ~= nil
	end

	-- Category page: the feature list for one category. Restored by _renderCurrent after every renderer
	-- rebuild (theme change, style switch) from runtime.ui.page, so it must always populate its own content.
	function self:_renderList(category)
		local model = navigationModel()
		local resolved, fellBack = NavigationView.ResolvePage(model, "Category:" .. tostring(category))
		if fellBack then
			self._page = { Kind = "Home" }
			self._history = {}
			jk.State:Set("runtime.ui.page", "Home")
			self:_renderHome()
			return
		end
		clearContent()
		self._page = { Kind = "Category", Category = category }
		self:_updateHeader()
		local section = NavigationView.Category(model, category)
		if category == "Supported Games" then
			SupportedGamesPanel.Render(content, jk, T, { ZIndex = 60, CardHeight = 132 })
			return
		end
		if category == "Script Center" then
			ScriptCenterPanel.Render(content, jk, T, { ZIndex = 60, Rerender = function() self:_renderCurrent() end })
			return
		end
		if section and section.Kind == "plugin" then
			PluginPage.Render(content, jk, T, scope, section.Id)
			return
		end
		local count = 0
		for _, info in ipairs(registry:List({ Type = "Feature", Category = category, IncludeHidden = false })) do
			if matchesFilter(info, model) then
				count = count + 1
				renderFeatureRow(info, count)
			end
		end
		if count == 0 then
			if (self._filter or "") ~= "" then
				renderEmpty("NO MATCHES", "Try another search term.")
			else
				renderEmpty("NO FEATURES", "This category has no features yet.")
			end
		end
		if category == "Keybinds" and (self._filter or "") == "" then KeybindPanel.Render(content, jk, T, self._contentScope) end
	end

	-- Search results across every registered category. The underlying page (self._page) is left untouched
	-- so Back returns to wherever search was opened from.
	function self:_renderSearch()
		local model = navigationModel()
		clearContent()
		self:_updateHeader()
		local count = 0
		for _, info in ipairs(registry:List({ Type = "Feature", IncludeHidden = false })) do
			if matchesFilter(info, model) then
				count = count + 1
				renderFeatureRow(info, count)
			end
		end
		if count == 0 then
			renderEmpty("NO MATCHES", "Try another search term.")
		end
	end

	function self:_renderHome()
		local model = navigationModel()
		clearContent()
		self._page = { Kind = "Home" }
		self:_updateHeader()

		local total, available, enabled = 0, 0, 0
		for _, info in ipairs(registry:List({ Type = "Feature", IncludeHidden = false })) do
			if NavigationView.FeatureVisible(model, info) then
				total = total + 1
				if info.Availability == "Available" then available = available + 1 end
				if info.Enabled then enabled = enabled + 1 end
			end
		end

		HomeDashboard.Build(content, { Jk = jk, Theme = T, Navigation = model, WidthOffset = -4, StartOrder = 1, ZIndex = 60, Navigate = function(target) table.insert(self._history, { Kind = "Home" }); self._page = { Kind = "Category", Category = target }; self._searchMode = false; clearSearchText(); jk.State:Set("runtime.ui.page", "Category:" .. target); self:_renderCurrent() end })

		local categoryTitle = Components.Section(content, {
			Title = "CATEGORIES",
			Description = "Choose a workspace instead of fitting every feature onto one screen.",
			Size = UDim2.new(1, -4, 0, 46),
		})
		categoryTitle.LayoutOrder = 12

		local categories = NavigationView.Categories(model)
		if #categories == 0 then
			renderEmpty("NO CATEGORIES", "No features are registered yet.")
		else
			for index, categoryEntry in ipairs(categories) do
				local category = categoryEntry.Category
				local count = #registry:List({ Type = "Feature", Category = category, IncludeHidden = false })
				local countLabel = "feature" .. (count == 1 and "" or "s")
				if categoryEntry.Kind == "plugin" then
					local page = jk.PluginUI and jk.PluginUI:GetPageModel(categoryEntry.Id)
					count = page and #page.Items or 0
					countLabel = "plugin control" .. (count == 1 and "" or "s")
				end
				local card = Components.Button({
					Name = "Category_" .. category,
					Size = UDim2.new(1, -4, 0, 62),
					Text = "",
					BackgroundColor3 = T.Surface2,
					HoverColor = T.Surface3,
					Parent = content,
				}, function()
					table.insert(self._history, { Kind = "Home" })
					self._page = { Kind = "Category", Category = category }
					self._searchMode = false
					clearSearchText()
					self:_renderCurrent()
				end, contentScope)
				card.LayoutOrder = index + 12
				card.ZIndex = 60
				local icon = create("Frame", {
					Size = UDim2.fromOffset(36, 36),
					Position = UDim2.fromOffset(12, 13),
					BackgroundColor3 = T.Surface3,
					BorderSizePixel = 0,
					Parent = card,
				}, { corner(10), stroke(T.BorderSoft, 0.76, 1) })
                local categoryIcon = create("ImageLabel", { Name = "CategoryIcon", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromOffset(22, 22), Position = UDim2.fromOffset(7, 7), Image = "", ScaleType = Enum.ScaleType.Fit, Parent = icon })
                if not AssetResolver.Apply(categoryIcon, IconRegistry.Path(IconRegistry.ForCategory(category), false), 0, IconRegistry.Tint(T, false)) then
                    categoryIcon.Visible = false
                    local iconText = label(icon, string.upper(string.sub(category, 1, 1)), UDim2.fromScale(1, 1), FONT.Bold, T.Accent, UDim2.new(), 10)
                    iconText.TextXAlignment = Enum.TextXAlignment.Center
                end
				label(card, category, UDim2.new(1, -105, 0, 18), FONT.Medium, T.Text, UDim2.fromOffset(60, 12), 13)
				label(card, tostring(count) .. " " .. countLabel, UDim2.new(1, -105, 0, 16), FONT.Regular, T.Muted, UDim2.fromOffset(60, 31), 10)
				local arrow = label(card, "›", UDim2.fromOffset(28, 62), FONT.Bold, T.Faint, UDim2.new(1, -34, 0, 0), 20)
				arrow.TextXAlignment = Enum.TextXAlignment.Center
			end

		end

		local settingsCard = Components.Button({
			Name = "OpenSettings",
			Size = UDim2.new(1, -4, 0, 54),
			Text = "",
			BackgroundColor3 = T.Surface2,
			HoverColor = T.Surface3,
			Parent = content,
		}, function()
			table.insert(self._history, { Kind = "Home" })
			self._page = { Kind = "Settings" }
			self._searchMode = false
			self._filter = ""
			clearSearchText()
			self:_renderCurrent()
		end, contentScope)
		settingsCard.LayoutOrder = 1000
		settingsCard.ZIndex = 60
		label(settingsCard, "SETTINGS", UDim2.new(1, -60, 0, 18), FONT.Medium, T.Text, UDim2.fromOffset(14, 9), 13)
		label(settingsCard, "Appearance and interface style", UDim2.new(1, -60, 0, 14), FONT.Regular, T.Muted, UDim2.fromOffset(14, 29), 10)
		local settingsArrow = label(settingsCard, "›", UDim2.fromOffset(28, 54), FONT.Bold, T.Faint, UDim2.new(1, -34, 0, 0), 20)
		settingsArrow.TextXAlignment = Enum.TextXAlignment.Center
	end


	function self:_renderSettings()
		clearContent()
		self._page = { Kind = "Settings" }
		self:_updateHeader()
		SettingsPanel.Render(content, jk, T, contentScope)
	end

	function self:_renderCurrent()
		if self._page.Kind == "Category" then
			local resolved, fellBack = NavigationView.ResolvePage(navigationModel(), "Category:" .. tostring(self._page.Category))
			if fellBack then
				self._page = { Kind = "Home" }
				self._history = {}
				jk.State:Set("runtime.ui.page", "Home")
			else
				self._page.Category = resolved
			end
		end
		if self._searchMode and self._filter ~= "" then
			self:_renderSearch()
		elseif self._page.Kind == "Category" then
			self:_renderList(self._page.Category)
		elseif self._page.Kind == "Settings" then
			self:_renderSettings()
		else
			self:_renderHome()
		end
	end

	function self:_updateHeader()
		local kind = self._page.Kind
		local hasBack = kind ~= "Home" or self._searchMode
		backButton.Visible = hasBack
		brandMark.Visible = not hasBack
		local titleX = hasBack and 48 or 44
		title.Position = UDim2.fromOffset(titleX, 2)
		subtitle.Position = UDim2.fromOffset(titleX, 20)
		if self._searchMode then
			title.Text = "SEARCH"
			subtitle.Text = "Across registered features"
		elseif kind == "Category" then
			title.Text = tostring(self._page.Category or "CATEGORY")
			subtitle.Text = self._filter ~= "" and "Filtered features" or "Feature workspace"
		elseif kind == "Search" then
			title.Text = "SEARCH"
			subtitle.Text = "Across registered features"
		elseif kind == "Settings" then
			title.Text = "SETTINGS"
			subtitle.Text = "Appearance and interface"
		else
			title.Text = "JKROUZT"
			subtitle.Text = "Mobile workspace"
		end
		searchHolder.Visible = self._searchMode
		content.Position = self._searchMode and UDim2.fromOffset(12, 126) or UDim2.fromOffset(12, 74)
		content.Size = self._searchMode and UDim2.new(1, -24, 1, -138) or UDim2.new(1, -24, 1, -86)
		backButton.Position = UDim2.fromOffset(0, 0)
		closeButton.Position = UDim2.new(1, 0, 0, 0)
		searchButton.Position = UDim2.new(1, -46, 0, 0)
		local encoded = "Home"
		if kind == "Category" then
			encoded = "Category:" .. tostring(self._page.Category)
		elseif kind == "Settings" then
			encoded = "Settings"
		end
		if jk.State:Get("runtime.ui.page") ~= encoded then
			jk.State:Set("runtime.ui.page", encoded)
		end
		if self._searchMode then
			searchButton.BackgroundColor3 = T.AccentWash
		else
			searchButton.BackgroundColor3 = T.Surface3
		end
	end

	function self:_goBack()
		if self._searchMode then
			self._searchMode = false
			self._filter = ""
			clearSearchText()
			if search:IsFocused() then
				search:ReleaseFocus()
			end
			self:_renderCurrent()
			return
		end
		local previous = table.remove(self._history)
		if previous and previous.Kind then
			self._page = previous
		else
			self._page = { Kind = "Home" }
		end
		self:_renderCurrent()
	end

	local function stale(id)
		return self._destroyed or id ~= self._transitionId
	end

	-- Open: the panel grows out of the J's current position and color; the body is revealed once the shape is under way.
	function self:_open()
		if self._destroyed or not gui.Parent or not self._hidden then
			return
		end
		updateGeometry() -- the viewport may have changed while closed; measure before animating
		self._transitionId += 1
		local id = self._transitionId
		self._busy = true
		self._hidden = false
		if self._dirty then
			self._dirty = false
			self:_renderCurrent()
		end
		self:_updateHeader()
		local g = self._geo
		local target = UDim2.fromOffset(g.X, g.Y)
		local targetSize = UDim2.fromOffset(g.W, g.H)
		local border = surface:FindFirstChildOfClass("UIStroke")
		local reversing = gui.Enabled and surface.Visible -- re-opening while a close is still running: continue from where it is
		gui.Enabled = true
		surface.Visible, surfaceShadow.Visible, dim.Visible, veil.Visible = true, true, true, true
		surface.Active = true
		-- The dim layer is visual only: it must never swallow touches meant for the game or Delta.
		dim.Active = false
		if not reversing then
			local origin, small = originPosition(), originSize()
			surface.Position, surface.Size = origin, small
			surfaceShadow.Position = origin + UDim2.fromOffset(0, 5)
			surfaceShadow.Size = UDim2.fromOffset(small.X.Offset + 10, small.Y.Offset + 10)
			surface.BackgroundColor3, veil.BackgroundColor3 = T.Surface3, T.Surface3
			surface.BackgroundTransparency, veil.BackgroundTransparency = 0, 0
			surfaceShadow.BackgroundTransparency, dim.BackgroundTransparency = 1, 1
			if border then border.Transparency = 0.8 end
		end
		tween(dim, 0.22, { BackgroundTransparency = 0.88 })
		tween(surfaceShadow, 0.28, {
			Position = target + UDim2.fromOffset(0, 5),
			Size = UDim2.fromOffset(g.W + 10, g.H + 10),
			BackgroundTransparency = 0.64,
		}, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		tween(surface, 0.30, {
			Position = target,
			Size = targetSize,
			BackgroundColor3 = T.Surface,
			BackgroundTransparency = 0,
		}, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		if border then
			tween(border, 0.24, { Transparency = 0.35 })
		end
		task.delay(0.07, function()
			if stale(id) then
				return
			end
			tween(veil, 0.20, { BackgroundColor3 = T.Surface, BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		end)
		refreshJOpacity()
		task.delay(0.34, function()
			if stale(id) then
				return
			end
			self._busy = false
			veil.Visible = false
			surface.BackgroundColor3 = T.Surface
			if self._geoDirty then
				self._geoDirty = false
				updateGeometry()
			end
		end)
	end

	-- Close: the body is covered first, then the panel shrinks into the J's *current* position and color.
	function self:_close()
		if self._destroyed or self._hidden then
			return
		end
		self._transitionId += 1
		local id = self._transitionId
		self._busy = true
		self._hidden = true
		if search:IsFocused() then
			search:ReleaseFocus()
		end
		-- Stop intercepting the moment closing begins.
		surface.Active = false
		dim.Active = false
		local origin, small = originPosition(), originSize()
		local border = surface:FindFirstChildOfClass("UIStroke")
		veil.Visible = true
		tween(veil, 0.12, { BackgroundColor3 = T.Surface3, BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		tween(surface, 0.24, {
			Position = origin,
			Size = small,
			BackgroundColor3 = T.Surface3,
		}, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
		task.delay(0.15, function()
			if not stale(id) then
				tween(surface, 0.09, { BackgroundTransparency = 1 })
			end
		end)
		tween(surfaceShadow, 0.22, {
			Position = origin + UDim2.fromOffset(0, 5),
			Size = UDim2.fromOffset(small.X.Offset + 10, small.Y.Offset + 10),
			BackgroundTransparency = 1,
		}, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
		tween(dim, 0.20, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
		if border then
			tween(border, 0.14, { Transparency = 1 })
		end
		refreshJOpacity()
		task.delay(0.29, function()
			if stale(id) then
				return
			end
			surface.Visible, surfaceShadow.Visible, dim.Visible, veil.Visible = false, false, false, false
			dim.Active = false
			gui.Enabled = false -- nothing of the workspace remains able to intercept input
			self._busy = false
		end)
	end

	function self:SetVisible(visible)
		visible = visible == true
		if visible then
			self:_open()
		elseif not self._hidden then
			self:_close()
		elseif not self._busy then
			-- Idempotent closed state: no invisible input-capturing workspace remains.
			surface.Visible, surface.Active = false, false
			dim.Visible, dim.Active = false, false
			surfaceShadow.Visible = false
			veil.Visible = false
			gui.Enabled = false
		end
	end

	function self:IsVisible()
		return not self._hidden
	end

	function self:Toggle()
		self:SetVisible(self._hidden)
	end

	-- Drag: tracks the exact pointer that pressed the J, so a second finger (or the thumbstick) can never move it.
	local DRAG_THRESHOLD = 8
	local function finishDrag()
		local moved = self._dragMoved
		self._dragging = false
		self._dragInput = nil
		setJSize(54, 0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		if moved then
			applyButtonPosition(self._jCenter, true)
			clearTrail()
			refreshJOpacity()
			task.delay(0.12, function()
				self._suppressTap = false
			end)
		end
	end

	connect(scope, jButton.InputBegan, function(input)
		if not isPointer(input) or self._dragInput then
			return
		end
		self._dragInput = input
		self._dragging = true
		self._dragMoved = false
		self._dragStart = input.Position
		self._buttonStart = currentButtonCenter()
		self._suppressTap = false
		setJSize(50, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	end)

	local uis = jk.Services.UserInputService
	if uis then
		connect(scope, uis.InputChanged, function(input)
			local tracked = self._dragInput
			if not self._dragging or not tracked then
				return
			end
			if tracked.UserInputType == Enum.UserInputType.Touch then
				if input ~= tracked then
					return
				end
			elseif input.UserInputType ~= Enum.UserInputType.MouseMovement then
				return
			end
			local delta = Vector2.new(input.Position.X - self._dragStart.X, input.Position.Y - self._dragStart.Y)
			if not self._dragMoved and delta.Magnitude > DRAG_THRESHOLD then
				self._dragMoved = true
				self._suppressTap = true
				setJSize(58, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out) -- lift
			end
			if self._dragMoved then
				applyButtonPosition(self._buttonStart + delta, false)
				updateTrail(self._jCenter)
			end
		end)
		connect(scope, uis.InputEnded, function(input)
			local tracked = self._dragInput
			if not tracked then
				return
			end
			local touch = tracked.UserInputType == Enum.UserInputType.Touch
			if (touch and input == tracked) or (not touch and input.UserInputType == Enum.UserInputType.MouseButton1) then
				finishDrag()
			end
		end)
	end

	connect(scope, jButton.Activated, function()
		if self._suppressTap or self._dragMoved then
			self._dragMoved = false
			return
		end
		self:Toggle()
	end)

	connect(scope, jButton.MouseEnter, function()
		tween(jButton, 0.10, { BackgroundColor3 = T.Surface4 })
		tween(jAccent, 0.10, { Size = UDim2.fromOffset(22, 2) })
	end)
	connect(scope, jButton.MouseLeave, function()
		tween(jButton, 0.12, { BackgroundColor3 = T.Surface3 })
		tween(jAccent, 0.12, { Size = UDim2.fromOffset(18, 2) })
	end)
	connect(scope, search:GetPropertyChangedSignal("Text"), function()
		if self._silent then
			return
		end
		self._filter = string.lower(search.Text or "")
		self:_renderCurrent()
	end)
	connect(scope, search.Focused, function()
		local s = searchHolder:FindFirstChildOfClass("UIStroke")
		if s then
			tween(s, 0.12, { Color = T.Accent, Transparency = 0.22 })
		end
	end)
	connect(scope, search.FocusLost, function()
		local s = searchHolder:FindFirstChildOfClass("UIStroke")
		if s then
			tween(s, 0.12, { Color = T.Border, Transparency = 0.60 })
		end
	end)

	local unsubscribe = registry:OnChange(function(kind, name)
		if self._hidden then
			self._dirty = true -- re-render on the next open instead of rebuilding an invisible workspace
			return
		end
		if kind == "registered" then
			self:_renderCurrent()
		elseif kind == "status" then
			if self._page.Kind == "Home" and not self._searchMode then
				self:_renderCurrent()
			else
				refreshRow(name)
			end
		end
	end)
	scope:OnCleanup(unsubscribe)

	scope:OnCleanup(function()
		self._destroyed = true
		self._contentScope:Destroy()
		if gui.Parent then
			gui:Destroy()
		end
		if controlGui.Parent then
			controlGui:Destroy()
		end
	end)

	gui.Parent = parent
	controlGui.Parent = parent
	updateGeometry()
	self._dirty = true

	-- The button remains visible even when the workspace is closed.
	jButton.Visible = true
	jShadow.Visible = true
	surface.Visible = false
	surfaceShadow.Visible = false
	dim.Visible = false
	self._hidden = true
	gui.Enabled = false
	controlGui.Enabled = true
	refreshJOpacity()

	return self
end

return Mobile
