-- UI/Components: reusable semantic components for Jkrouzt styles.
-- Components own interaction behavior; styles decide composition and tokens.
local Components = {}

local function create(className, props, children)
	local instance = Instance.new(className)
	local parent
	for key, value in pairs(props or {}) do
		if key == "Parent" then
			parent = value
		else
			instance[key] = value
		end
	end
	for _, child in ipairs(children or {}) do
		child.Parent = instance
	end
	instance.Parent = parent
	return instance
end

Components.Theme = {
	Background = Color3.fromRGB(9, 10, 13),
	Surface = Color3.fromRGB(17, 19, 23),
	Surface2 = Color3.fromRGB(21, 24, 29),
	Surface3 = Color3.fromRGB(27, 31, 37),
	Surface4 = Color3.fromRGB(34, 39, 47),
	Border = Color3.fromRGB(66, 72, 84),
	BorderSoft = Color3.fromRGB(52, 58, 69),
	Focus = Color3.fromRGB(116, 159, 255),
	Divider = Color3.fromRGB(52, 58, 69),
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
	Info = Color3.fromRGB(115, 199, 255),
	White = Color3.fromRGB(255, 255, 255),
}

-- Renderers copy this at load time and re-apply their own theme in new(); load order never decides colors.
Components.DefaultTheme = Components.Theme

Components.Radius = {
	Dock = 17,
	Surface = 16,
	Card = 12,
	Row = 10,
	Control = 8,
	Pill = 99,
}

Components.Spacing = {
	XS = 4,
	SM = 8,
	MD = 12,
	LG = 16,
	XL = 20,
	XXL = 24,
	Section = 28,
}

Components.Font = {
	Regular = Enum.Font.Gotham,
	Medium = Enum.Font.GothamMedium,
	Bold = Enum.Font.GothamBold,
}

-- Surface depth: how much the lower edge of a Card is darkened by a multiplicative gradient (0 = off). Set by the Interface
-- before each renderer is built (see UI/EffectManager:DepthStrength); the built-in Default theme stays at 0.
Components.Depth = 0
-- Set by UI/Icon at load: function(parent, options) -> handle. Nil means native icons are unavailable (ASCII fallbacks apply).
Components.CreateIcon = nil

Components.Motion = {
	Fast = 0.09,
	Normal = 0.14,
	Slow = 0.22,
	Surface = 0.28,
}

function Components.New(className, props, children)
	return create(className, props, children)
end

function Components.Corner(radius)
	return create("UICorner", { CornerRadius = UDim.new(0, radius or Components.Radius.Control) })
end

function Components.Stroke(color, transparency, thickness)
	return create("UIStroke", {
		Color = color or Components.Theme.Border,
		Transparency = transparency == nil and 0.68 or transparency,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Components.Label(props)
	local merged = {
		BackgroundTransparency = 1,
		Font = Components.Font.Regular,
		TextSize = 13,
		TextColor3 = Components.Theme.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	}
	for key, value in pairs(props or {}) do merged[key] = value end
	return create("TextLabel", merged)
end

function Components.Line(parent, options)
	options = options or {}
	return create("Frame", {
		Name = options.Name or "Divider",
		Size = options.Size or UDim2.new(1, 0, 0, 1),
		Position = options.Position or UDim2.new(),
		BackgroundColor3 = options.Color or Components.Theme.BorderSoft,
		BackgroundTransparency = options.Transparency == nil and 0.50 or options.Transparency,
		BorderSizePixel = 0,
		Parent = parent,
	})
end

local function connect(scope, signal, callback)
	if scope and signal then
		scope:Connect(signal, callback)
	elseif signal then
		signal:Connect(callback)
	end
end

local function tween(instance, duration, properties, easing)
	local service = game:GetService("TweenService")
	local info = TweenInfo.new(duration, easing or Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local animation = service:Create(instance, info, properties)
	animation:Play()
	return animation
end

local function merge(base, overrides)
	for key, value in pairs(overrides or {}) do base[key] = value end
	return base
end


-- Shared helpers for components and the control layer (UI/Widgets, UI/Controls).
Components.Tween = tween

-- Compound controls return wrapper tables, simple ones return Instances. Reading a missing member of an
-- Instance throws in Roblox, so renderers must go through RootOf instead of `control.Root or control`.
function Components.RootOf(control)
	if typeof(control) == "Instance" then
		return control
	end
	if type(control) == "table" then
		local root = rawget(control, "Root")
		if typeof(root) == "Instance" then
			return root
		end
	end
	return nil
end

function Components.DecimalsOf(step)
	local n = tonumber(step)
	if not n or n <= 0 or n % 1 == 0 then
		return 0
	end
	local text = string.format("%.4f", n)
	text = string.gsub(text, "0+$", "")
	local fraction = string.match(text, "%.(%d*)$")
	return fraction and #fraction or 0
end

function Components.Round(value, decimals)
	local factor = 10 ^ (decimals or 0)
	return math.floor(value * factor + 0.5) / factor
end

function Components.FormatNumber(value, decimals, suffix)
	local text
	if decimals and decimals > 0 then
		text = string.format("%." .. tostring(decimals) .. "f", value)
	else
		text = tostring(math.floor(value + 0.5))
	end
	return text .. (suffix or "")
end

function Components.FindScreenGui(instance)
	local node = instance
	while node and not node:IsA("ScreenGui") do
		node = node.Parent
	end
	return node
end

function Components.Contains(guiObject, point)
	if not guiObject or not guiObject.Parent then
		return false
	end
	local position, size = guiObject.AbsolutePosition, guiObject.AbsoluteSize
	return point.X >= position.X and point.X <= position.X + size.X and point.Y >= position.Y and point.Y <= position.Y + size.Y
end

-- Disables the nearest ScrollingFrame while a drag is in progress so dragging a slider or color field
-- does not also scroll the page. Reference counted: two simultaneous drags restore the original state once.
local scrollLocks = setmetatable({}, { __mode = "k" })
function Components.LockScroll(guiObject)
	local node = guiObject and guiObject.Parent
	while node and not node:IsA("ScrollingFrame") do
		node = node.Parent
	end
	if not node then
		return function() end
	end
	local entry = scrollLocks[node]
	if not entry then
		entry = { Count = 0, Previous = node.ScrollingEnabled }
		scrollLocks[node] = entry
	end
	if entry.Count == 0 then
		entry.Previous = node.ScrollingEnabled
		node.ScrollingEnabled = false
	end
	entry.Count += 1
	local released = false
	return function()
		if released then
			return
		end
		released = true
		entry.Count -= 1
		if entry.Count <= 0 then
			entry.Count = 0
			node.ScrollingEnabled = entry.Previous
		end
	end
end

-- Pointer helper: the press that started a drag is tracked by its InputObject, so a second finger (or an
-- unrelated mouse movement) cannot hijack a drag.
function Components.IsDragMove(dragInput, inputObject)
	if not dragInput then
		return false
	end
	if dragInput.UserInputType == Enum.UserInputType.Touch then
		return inputObject == dragInput
	end
	return inputObject.UserInputType == Enum.UserInputType.MouseMovement
end

function Components.IsDragEnd(dragInput, inputObject)
	if not dragInput then
		return false
	end
	if dragInput.UserInputType == Enum.UserInputType.Touch then
		return inputObject == dragInput
	end
	return inputObject.UserInputType == Enum.UserInputType.MouseButton1
end

function Components.IsPointerPress(inputObject)
	local kind = inputObject.UserInputType
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

local buttonControllers = setmetatable({}, { __mode = "k" })

-- Press feedback uses a UIScale child instead of resizing the button, so layouts that change a button's
-- Size after creation (stacked rows, flexible widths) are never fought by a hover/press tween.
function Components.Button(props, onClick, scope)
	props = props or {}
	local baseColor = props.BackgroundColor3 or Components.Theme.Surface3
	local hoverColor = props.HoverColor or Components.Theme.Surface4
	local pressedColor = props.PressedColor or Components.Theme.Surface2
	local baseText = props.TextColor3 or Components.Theme.Text
	local baseAlpha = tonumber(props.BackgroundTransparency) or 0
	local disabled = props.Enabled == false
	local merged = merge({
		AutoButtonColor = false,
		Active = not disabled,
		BackgroundColor3 = baseColor,
		BorderSizePixel = 0,
		Font = Components.Font.Medium,
		TextSize = 12,
		TextColor3 = baseText,
	}, props)
	local radius = tonumber(merged.CornerRadius) or Components.Radius.Control
	local strokeColor = merged.StrokeColor or Components.Theme.Border
	local strokeTransparency = merged.StrokeTransparency == nil and 0.74 or merged.StrokeTransparency
	merged.CornerRadius = nil
	merged.StrokeColor = nil
	merged.StrokeTransparency = nil
	merged.HoverColor = nil
	merged.PressedColor = nil
	merged.Enabled = nil
	local button = create("TextButton", merged, {
		Components.Corner(radius),
		Components.Stroke(strokeColor, strokeTransparency, 1),
	})
	local scale = create("UIScale", { Scale = 1, Parent = button })
	local hovered = false

	local function paintDisabled()
		if disabled then
			button.BackgroundTransparency = math.min(1, baseAlpha + 0.30)
			button.TextColor3 = Components.Theme.Faint
		else
			button.BackgroundTransparency = baseAlpha
			button.TextColor3 = baseText
		end
	end
	if disabled then
		paintDisabled()
	end

	connect(scope, button.MouseEnter, function()
		hovered = true
		if disabled then return end
		tween(button, Components.Motion.Fast, { BackgroundColor3 = hoverColor })
	end)
	connect(scope, button.MouseLeave, function()
		hovered = false
		if disabled then return end
		tween(button, Components.Motion.Normal, { BackgroundColor3 = baseColor })
		tween(scale, Components.Motion.Fast, { Scale = 1 })
	end)
	connect(scope, button.MouseButton1Down, function()
		if disabled then return end
		tween(button, 0.07, { BackgroundColor3 = pressedColor })
		tween(scale, 0.07, { Scale = 0.96 })
	end)
	connect(scope, button.MouseButton1Up, function()
		if disabled then return end
		tween(button, 0.09, { BackgroundColor3 = hovered and hoverColor or baseColor })
		tween(scale, 0.14, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
	if onClick then
		connect(scope, button.Activated, function(...)
			if disabled then return end
			onClick(...)
		end)
	end

	buttonControllers[button] = {
		SetEnabled = function(enabled)
			disabled = enabled == false
			button.Active = not disabled
			if disabled then
				scale.Scale = 1
			end
			paintDisabled()
			if not disabled then
				button.BackgroundColor3 = baseColor
			end
		end,
		SetBaseText = function(color)
			baseText = color
			if not disabled then
				button.TextColor3 = color
			end
		end,
	}
	return button
end

-- Enable/disable a Components.Button after creation (keeps hover/press logic consistent).
function Components.SetButtonEnabled(button, enabled)
	local controller = buttonControllers[button]
	if controller then
		controller.SetEnabled(enabled)
	else
		button.Active = enabled ~= false
	end
end

-- Changes the resting text color of a Components.Button (disabled look is preserved).
function Components.SetButtonTextColor(button, color)
	local controller = buttonControllers[button]
	if controller then
		controller.SetBaseText(color)
	else
		button.TextColor3 = color
	end
end

function Components.IconButton(parent, options, scope)
	options = options or {}
	local button = Components.Button({
		Name = options.Name or "IconButton",
		Size = options.Size or UDim2.new(0, 36, 0, 36),
		Text = options.Icon or "•",
		TextSize = options.TextSize or 14,
		TextColor3 = options.TextColor3 or Components.Theme.Muted,
		BackgroundColor3 = options.BackgroundColor3 or Components.Theme.Surface3,
		HoverColor = options.HoverColor or Components.Theme.Surface4,
		Parent = parent,
	}, options.OnClick, scope)
	button.TextXAlignment = Enum.TextXAlignment.Center
	button.TextYAlignment = Enum.TextYAlignment.Center
	-- IconKind draws a native icon (see UI/Icon) instead of text; options.Icon stays as the plain-text fallback.
	if options.IconKind and Components.CreateIcon then
		local handle = Components.CreateIcon(button, { Name = "Icon", Kind = options.IconKind, Size = options.IconSize or 16, Color = options.TextColor3 or Components.Theme.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = button.ZIndex + 1 })
		if handle and handle.Valid then
			button.Text = ""
		else
			handle.Destroy()
		end
	end
	return button
end

function Components.Toggle(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local enabled = options.Value == true
	local active = options.Enabled ~= false
	local width = options.Width or 54
	local height = options.Height or 30
	local holder = create("TextButton", {
		Name = options.Name or "Toggle",
		AutoButtonColor = false,
		Active = active,
		BackgroundColor3 = enabled and theme.AccentStrong or theme.Surface,
		BackgroundTransparency = active and 0 or 0.48,
		BorderSizePixel = 0,
		Size = UDim2.new(0, width, 0, height),
		Text = "",
		ZIndex = options.ZIndex or 8,
		Parent = parent,
	}, { Components.Corner(theme and Components.Radius.Pill or 99), Components.Stroke(enabled and theme.Accent or theme.Border, enabled and 0.48 or 0.72, 1) })
	local border = holder:FindFirstChildOfClass("UIStroke")
	local trackGlow = create("Frame", {
		Name = "Glow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -6, 1, -6),
		BackgroundColor3 = theme.Accent,
		BackgroundTransparency = enabled and 0.72 or 1,
		BorderSizePixel = 0,
		ZIndex = (options.ZIndex or 8) + 1,
		Parent = holder,
	}, { Components.Corner(Components.Radius.Pill) })
	local knob = create("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = enabled and UDim2.new(1, -15, 0.5, 0) or UDim2.new(0, 15, 0.5, 0),
		Size = UDim2.new(0, 18, 0, 18),
		BackgroundColor3 = enabled and theme.White or theme.Muted,
		BorderSizePixel = 0,
		ZIndex = (options.ZIndex or 8) + 2,
		Parent = holder,
	}, { Components.Corner(Components.Radius.Pill) })

	local value = enabled
	local hovered = false
	local function apply(nextValue, animate)
		value = nextValue == true
		local position = value and UDim2.new(1, -15, 0.5, 0) or UDim2.new(0, 15, 0.5, 0)
		local background = value and theme.AccentStrong or theme.Surface
		local knobColor = value and theme.White or theme.Muted
		local alpha = active and 0 or 0.48
		if animate then
			tween(holder, 0.16, { BackgroundColor3 = background, BackgroundTransparency = alpha })
			tween(trackGlow, 0.18, { BackgroundTransparency = value and (hovered and 0.56 or 0.72) or 1 })
			tween(knob, 0.16, { Position = position, BackgroundColor3 = knobColor })
			if border then tween(border, 0.16, { Color = value and theme.Accent or theme.Border, Transparency = value and 0.48 or 0.72 }) end
		else
			holder.BackgroundColor3 = background
			holder.BackgroundTransparency = alpha
			trackGlow.BackgroundTransparency = value and 0.72 or 1
			knob.Position = position
			knob.BackgroundColor3 = knobColor
			if border then border.Color = value and theme.Accent or theme.Border end
		end
	end

	connect(scope, holder.MouseEnter, function()
		if not active then return end
		hovered = true
		tween(trackGlow, 0.10, { BackgroundTransparency = value and 0.56 or 0.90 })
		tween(knob, 0.10, { Size = UDim2.new(0, 20, 0, 20) })
	end)
	connect(scope, holder.MouseLeave, function()
		hovered = false
		if not active then return end
		tween(trackGlow, 0.12, { BackgroundTransparency = value and 0.72 or 1 })
		tween(knob, 0.12, { Size = UDim2.new(0, 18, 0, 18) })
	end)
	connect(scope, holder.MouseButton1Down, function()
		if active then tween(knob, 0.07, { Size = UDim2.new(0, 15, 0, 15) }) end
	end)
	connect(scope, holder.MouseButton1Up, function()
		if active then tween(knob, 0.09, { Size = UDim2.new(0, 18, 0, 18) }) end
	end)
	connect(scope, holder.Activated, function()
		if not active then return end
		apply(not value, true)
		if options.OnChanged then options.OnChanged(value) end
	end)

	return {
		Root = holder,
		Knob = knob,
		Glow = trackGlow,
		Stroke = border,
		GetValue = function() return value end,
		SetValue = function(nextValue, animate) apply(nextValue, animate == true) end,
		SetEnabled = function(flag)
			active = flag ~= false
			holder.Active = active
			apply(value, true)
		end,
	}
end

function Components.Slider(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local minimum = tonumber(options.Minimum) or 0
	local maximum = tonumber(options.Maximum) or 100
	if maximum <= minimum then maximum = minimum + 1 end
	local step = tonumber(options.Step)
	if step and step <= 0 then step = nil end
	local decimals = step and Components.DecimalsOf(step) or 0
	local value = math.clamp(tonumber(options.Value) or minimum, minimum, maximum)
	local active = options.Enabled ~= false
	local width = options.Width or 128
	local height = options.Height or 28
	local uis = options.UserInputService or game:GetService("UserInputService")

	local root = create("Frame", {
		Name = options.Name or "Slider",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, width, 0, height),
		Parent = parent,
	})
	local track = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 0, 5),
		BackgroundColor3 = theme.Surface,
		BorderSizePixel = 0,
		Parent = root,
	}, { Components.Corner(Components.Radius.Pill), Components.Stroke(theme.Border, 0.82, 1) })
	local fill = create("Frame", {
		Size = UDim2.new((value - minimum) / (maximum - minimum), 0, 1, 0),
		BackgroundColor3 = theme.Accent,
		BorderSizePixel = 0,
		Parent = track,
	}, { Components.Corner(Components.Radius.Pill) })
	local knob = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new((value - minimum) / (maximum - minimum), 0, 0.5, 0),
		Size = UDim2.new(0, 14, 0, 14),
		BackgroundColor3 = theme.White,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = track,
	}, { Components.Corner(Components.Radius.Pill) })
	local focusRing = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = knob.Position,
		Size = UDim2.new(0, 20, 0, 20),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = track,
	}, { Components.Corner(Components.Radius.Pill), Components.Stroke(theme.Accent, 1, 1) })
	local ringStroke = focusRing:FindFirstChildOfClass("UIStroke")
	-- Wider than the visible track so a thumb can hit it comfortably.
	local input = create("TextButton", {
		Active = active,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 14, 1, 20),
		Position = UDim2.new(0, -7, 0, -10),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 6,
		Parent = root,
	})

	local dragging = false
	local dragInput = nil
	local hovered = false
	local releaseScroll = nil

	local function paintEnabled()
		track.BackgroundTransparency = active and 0 or 0.45
		fill.BackgroundTransparency = active and 0 or 0.35
		knob.BackgroundTransparency = active and 0 or 0.35
	end
	paintEnabled()

	local function snap(number)
		if step then
			local snapped = minimum + math.floor((number - minimum) / step + 0.5) * step
			if decimals > 0 then
				snapped = Components.Round(snapped, decimals)
			end
			return snapped
		end
		return number
	end

	local function knobSize()
		if dragging then return 18 end
		return hovered and 16 or 14
	end

	local function setValue(newValue, animate, emit)
		local nextValue = math.clamp(snap(tonumber(newValue) or value), minimum, maximum)
		local changed = nextValue ~= value
		value = nextValue
		local alpha = (value - minimum) / (maximum - minimum)
		if animate then
			tween(fill, 0.12, { Size = UDim2.new(alpha, 0, 1, 0) })
			tween(knob, 0.12, { Position = UDim2.new(alpha, 0, 0.5, 0), Size = UDim2.new(0, knobSize(), 0, knobSize()) })
			tween(focusRing, 0.12, { Position = UDim2.new(alpha, 0, 0.5, 0) })
		else
			fill.Size = UDim2.new(alpha, 0, 1, 0)
			knob.Position = UDim2.new(alpha, 0, 0.5, 0)
			focusRing.Position = knob.Position
		end
		if emit and changed and options.OnChanged then
			options.OnChanged(value)
		end
	end
	local function setFromX(x)
		local alpha = math.clamp((x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
		setValue(minimum + (maximum - minimum) * alpha, false, true)
	end

	local function endDrag()
		if not dragging then return end
		dragging = false
		dragInput = nil
		if releaseScroll then
			releaseScroll()
			releaseScroll = nil
		end
		tween(knob, 0.12, { Size = UDim2.new(0, knobSize(), 0, knobSize()) })
		if ringStroke then tween(ringStroke, 0.14, { Transparency = 1 }) end
		if options.OnCommit then options.OnCommit(value) end
	end

	connect(scope, input.MouseEnter, function()
		if not active then return end
		hovered = true
		if not dragging then
			tween(knob, 0.10, { Size = UDim2.new(0, 16, 0, 16) })
			tween(focusRing, 0.10, { Size = UDim2.new(0, 22, 0, 22) })
		end
	end)
	connect(scope, input.MouseLeave, function()
		hovered = false
		if not active or dragging then return end
		tween(knob, 0.12, { Size = UDim2.new(0, 14, 0, 14) })
		tween(focusRing, 0.12, { Size = UDim2.new(0, 20, 0, 20) })
	end)
	connect(scope, input.InputBegan, function(inputObject)
		if not active or dragging or not Components.IsPointerPress(inputObject) then return end
		dragging = true
		dragInput = inputObject
		releaseScroll = Components.LockScroll(root)
		tween(knob, 0.08, { Size = UDim2.new(0, 18, 0, 18) })
		if ringStroke then tween(ringStroke, 0.10, { Transparency = 0.45 }) end
		setFromX(inputObject.Position.X)
	end)
	connect(scope, uis.InputChanged, function(inputObject)
		if dragging and Components.IsDragMove(dragInput, inputObject) then
			setFromX(inputObject.Position.X)
		end
	end)
	connect(scope, uis.InputEnded, function(inputObject)
		if dragging and Components.IsDragEnd(dragInput, inputObject) then
			endDrag()
		end
	end)
	if scope and scope.OnCleanup then
		scope:OnCleanup(function()
			if releaseScroll then
				releaseScroll()
				releaseScroll = nil
			end
		end)
	end

	return {
		Root = root,
		Track = track,
		Fill = fill,
		Knob = knob,
		FocusRing = focusRing,
		Input = input,
		GetValue = function() return value end,
		SetValue = function(newValue, animate) setValue(newValue, animate == true, false) end,
		SetEnabled = function(flag)
			active = flag ~= false
			input.Active = active
			paintEnabled()
			if not active then endDrag() end
		end,
		IsDragging = function() return dragging end,
	}
end

function Components.Keybind(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local listening = false
	local active = options.Enabled ~= false
	local allowClear = options.AllowClear ~= false
	local currentValue = tostring(options.Value or "None")
	if currentValue == "" or currentValue == "Unknown" then currentValue = "None" end
	local uis = options.UserInputService or game:GetService("UserInputService")
	local button = Components.Button({
		Name = options.Name or "Keybind",
		Size = UDim2.new(0, options.Width or 78, 0, options.Height or 30),
		Text = currentValue,
		TextSize = options.TextSize or 9,
		TextColor3 = currentValue == "None" and theme.Muted or theme.Text,
		BackgroundColor3 = theme.Surface3,
		Parent = parent,
	}, nil, scope)
	if not active then Components.SetButtonEnabled(button, false) end
	local prompt = create("Frame", {
		Name = "Listening",
		Size = UDim2.new(1, 0, 0, 2),
		Position = UDim2.new(0, 0, 1, -2),
		BackgroundColor3 = theme.Accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = button,
	}, { Components.Corner(Components.Radius.Pill) })

	local function paint()
		button.Text = currentValue
		Components.SetButtonTextColor(button, currentValue == "None" and theme.Muted or theme.Text)
	end

	local function stopListening()
		if not listening then return end
		listening = false
		paint()
		tween(prompt, 0.15, { BackgroundTransparency = 1 })
	end

	local function startListening()
		listening = true
		button.Text = "PRESS KEY"
		button.TextColor3 = theme.Accent
		tween(prompt, 0.12, { BackgroundTransparency = 0.1 })
	end

	connect(scope, button.Activated, function()
		if not active then return end
		if listening then stopListening() else startListening() end
	end)
	connect(scope, uis.InputBegan, function(inputObject, processed)
		if not listening then return end
		local kind = inputObject.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			-- A press elsewhere cancels; a press on the button is handled by its own Activated.
			if not Components.Contains(button, inputObject.Position) then stopListening() end
			return
		end
		if kind ~= Enum.UserInputType.Keyboard then return end
		local code = inputObject.KeyCode
		if code == Enum.KeyCode.Escape then
			stopListening()
			return
		end
		if processed or code == Enum.KeyCode.Unknown then return end
		listening = false
		tween(prompt, 0.15, { BackgroundTransparency = 1 })
		if allowClear and (code == Enum.KeyCode.Backspace or code == Enum.KeyCode.Delete) then
			currentValue = "None"
			paint()
			if options.OnChanged then options.OnChanged(Enum.KeyCode.Unknown) end
			return
		end
		currentValue = code.Name
		paint()
		if options.OnChanged then options.OnChanged(code) end
	end)

	return {
		Root = button,
		Prompt = prompt,
		GetValue = function() return currentValue end,
		SetValue = function(value)
			listening = false
			currentValue = tostring(value or "None")
			if currentValue == "" or currentValue == "Unknown" then currentValue = "None" end
			paint()
			prompt.BackgroundTransparency = 1
		end,
		SetEnabled = function(flag)
			active = flag ~= false
			if not active then stopListening() end
			Components.SetButtonEnabled(button, active)
		end,
		Cancel = stopListening,
	}
end

-- Dropdown options may be plain values ("Off", 60) or records { Label = "60 FPS", Value = 60 }.
-- The menu renders in a ScreenGui overlay so it escapes ScrollingFrame clipping.
function Components.Dropdown(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local choices = options.Options or {}
	local selected = options.Value
	local active = options.Enabled ~= false
	local open = false
	local stale = false
	local popup, overlay, searchBox, popupTween
	local popupHeight = 0
	local popupWidth = options.Width or 122
	local rowHeight = 28
	local maxPopupHeight = options.MaxPopupHeight or 180
	local padding = 10
	local uis = options.UserInputService or game:GetService("UserInputService")

	local function labelOf(choice)
		if type(choice) == "table" then
			return tostring(choice.Label ~= nil and choice.Label or choice.Value)
		end
		return tostring(choice)
	end
	local function valueOf(choice)
		if type(choice) == "table" then
			if choice.Value ~= nil then return choice.Value end
			return choice.Label
		end
		return choice
	end
	local function displayText()
		if selected ~= nil then
			for _, choice in ipairs(choices) do
				if valueOf(choice) == selected then return labelOf(choice) end
			end
			return tostring(selected)
		end
		return tostring(options.Placeholder or "Select")
	end
	local function wantsSearch()
		if options.Searchable ~= nil then return options.Searchable == true end
		return #choices >= 10
	end

	local button = Components.Button({
		Name = options.Name or "Dropdown",
		Size = UDim2.new(0, popupWidth, 0, options.Height or 30),
		Text = displayText(),
		TextSize = options.TextSize or 9,
		TextColor3 = selected ~= nil and theme.Text or theme.Muted,
		BackgroundColor3 = theme.Surface3,
		Parent = parent,
	}, nil, scope)
	if not active then Components.SetButtonEnabled(button, false) end
	button.TextXAlignment = Enum.TextXAlignment.Left
	button.TextTruncate = Enum.TextTruncate.AtEnd
	create("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 22), Parent = button })
	-- Native-drawn chevron (no font glyph, no asset file). Inside the padded button a child's Position is relative to the
	-- padded area, so the icon is centered 12px past its right edge (22px padding minus half the icon).
	local chevronIcon = Components.CreateIcon and Components.CreateIcon(button, { Name = "Chevron", Kind = "chevron-down", Size = 12, Color = theme.Faint, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, 12, 0.5, 0), ZIndex = button.ZIndex + 1 })
	local chevron = chevronIcon and chevronIcon.Root or Components.Label({
		Parent = button, Text = "v", Size = UDim2.new(0, 18, 1, 0), Position = UDim2.new(1, 2, 0, 0),
		Font = Components.Font.Bold, TextSize = 11, TextColor3 = theme.Faint, ZIndex = button.ZIndex + 1,
	})
	local function setChevronColor(color)
		if chevronIcon then chevronIcon.SetColor(color) else chevron.TextColor3 = color end
	end

	local function cancelPopupTween()
		if popupTween then pcall(function() popupTween:Cancel() end); popupTween = nil end
	end

	local function destroyPopup()
		cancelPopupTween()
		if overlay then overlay:Destroy() end
		overlay, popup, searchBox = nil, nil, nil
		stale = false
	end
	if scope and scope.OnCleanup then scope:OnCleanup(destroyPopup) end

	local function updatePopupPosition(animate)
		if not open or not popup or not overlay or not button.Parent then return end
		local bounds = overlay.AbsoluteSize
		if bounds.X <= 0 or bounds.Y <= 0 then return end
		local bpos, bsize = button.AbsolutePosition, button.AbsoluteSize
		local overlayPos = overlay.AbsolutePosition
		local x = bpos.X - overlayPos.X
		local y = bpos.Y - overlayPos.Y
		local gap = 5
		local below = bounds.Y - (y + bsize.Y) - gap - 8
		local above = y - gap - 8
		local rows = math.max(1, #choices)
		local desired = math.min(maxPopupHeight, rows * rowHeight + padding + (searchBox and rowHeight or 0))
		local openBelow = below >= math.min(desired, rowHeight + padding) or below >= above
		local available = math.max(42, openBelow and below or above)
		popupHeight = math.min(desired, available)
		local finalY = openBelow and (y + bsize.Y + gap) or (y - gap - popupHeight)
		local width = math.min(math.max(bsize.X, popupWidth), math.max(80, bounds.X - 16))
		local finalX = math.clamp(x, 8, math.max(8, bounds.X - width - 8))
		popup.Position = UDim2.fromOffset(finalX, finalY)
		popup.Size = UDim2.new(0, width, 0, popupHeight)
		if animate then
			cancelPopupTween()
			popup.Size = UDim2.new(0, width, 0, 1)
			popupTween = game:GetService("TweenService"):Create(popup, TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Size = UDim2.new(0, width, 0, popupHeight) })
			popupTween:Play()
		end
	end

	local function close()
		if not open then return end
		open = false
		cancelPopupTween()
		if popup then
			local closeTween = game:GetService("TweenService"):Create(popup, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = UDim2.new(0, popup.AbsoluteSize.X, 0, 1) })
			popupTween = closeTween
			closeTween:Play()
			closeTween.Completed:Connect(function()
				if not open and popup then popup.Visible = false end
			end)
		end
		setChevronColor(theme.Faint)
		tween(chevron, 0.12, { Rotation = 0 })
	end

	local function setSelected(choice, index, emit)
		selected = valueOf(choice)
		button.Text = labelOf(choice)
		Components.SetButtonTextColor(button, theme.Text)
		stale = true -- row colors are baked into each option's hover state; rebuild on next open
		close()
		if emit and options.OnChanged then options.OnChanged(selected, index) end
	end

	local function buildPopup()
		if popup then return true end
		local screenGui = Components.FindScreenGui(button)
		if not screenGui then return false end
		overlay = create("Frame", {
			Name = (options.Name or "Dropdown") .. "Overlay",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.fromScale(0, 0),
			Size = UDim2.fromScale(1, 1),
			Active = false,
			Visible = false,
			ZIndex = 100,
			Parent = screenGui,
		})
		-- A menu left open while its workspace is hidden must not reappear with stale geometry.
		screenGui:GetPropertyChangedSignal("Enabled"):Connect(function()
			if not screenGui.Enabled then close() end
		end)
		popup = create("ScrollingFrame", {
			Name = (options.Name or "Dropdown") .. "Options",
			Visible = false,
			BackgroundColor3 = theme.Surface2,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			Position = UDim2.new(),
			Size = UDim2.new(0, popupWidth, 0, 1),
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = theme.Accent,
			ScrollBarImageTransparency = 0.25,
			ClipsDescendants = true,
			Active = true,
			ZIndex = 101,
			Parent = overlay,
		}, { Components.Corner(Components.Radius.Control), Components.Stroke(theme.Border, 0.32, 1) })
		create("UIPadding", { PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5), PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5), Parent = popup })
		create("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder, Parent = popup })

		if wantsSearch() then
			searchBox = create("TextBox", {
				Name = "Search",
				LayoutOrder = 0,
				Size = UDim2.new(1, 0, 0, rowHeight - 2),
				BackgroundColor3 = theme.Surface,
				BorderSizePixel = 0,
				ClearTextOnFocus = false,
				Text = "",
				PlaceholderText = "Search...",
				PlaceholderColor3 = theme.Faint,
				TextColor3 = theme.Text,
				Font = Components.Font.Regular,
				TextSize = 10,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 102,
				Parent = popup,
			}, { Components.Corner(Components.Radius.Control), create("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }) })
			local box = searchBox
			box:GetPropertyChangedSignal("Text"):Connect(function()
				local needle = string.lower(box.Text)
				for _, child in ipairs(popup and popup:GetChildren() or {}) do
					if child:IsA("TextButton") then
						child.Visible = needle == "" or string.find(string.lower(child.Text), needle, 1, true) ~= nil
					end
				end
			end)
		end

		if #choices == 0 then
			Components.Label({
				Name = "Empty",
				Parent = popup,
				LayoutOrder = 1,
				Size = UDim2.new(1, 0, 0, rowHeight - 2),
				Text = options.EmptyText or "No options",
				TextSize = 10,
				TextColor3 = theme.Faint,
				ZIndex = 102,
			})
		end
		for index, choice in ipairs(choices) do
			local isSelected = selected ~= nil and valueOf(choice) == selected
			local optionButton = Components.Button({
				Name = "Option_" .. tostring(index),
				Size = UDim2.new(1, 0, 0, rowHeight - 2),
				Text = labelOf(choice),
				TextSize = 10,
				TextColor3 = isSelected and theme.Text or theme.Muted,
				BackgroundColor3 = isSelected and theme.AccentWash or theme.Surface3,
				ZIndex = 102,
				Parent = popup,
			}, function() setSelected(choice, index, true) end, nil)
			optionButton.LayoutOrder = index
			optionButton.TextXAlignment = Enum.TextXAlignment.Left
			optionButton.TextTruncate = Enum.TextTruncate.AtEnd
			create("UIPadding", { PaddingLeft = UDim.new(0, 11), PaddingRight = UDim.new(0, 6), Parent = optionButton })
			create("Frame", {
				Name = "Mark",
				Position = UDim2.new(0, -7, 0.5, -6),
				Size = UDim2.new(0, 2, 0, 12),
				BackgroundColor3 = theme.Accent,
				BackgroundTransparency = isSelected and 0 or 1,
				BorderSizePixel = 0,
				ZIndex = 103,
				Parent = optionButton,
			}, { Components.Corner(Components.Radius.Pill) })
		end
		return true
	end

	connect(scope, button.Activated, function()
		if not active then return end
		if open then close() return end
		if options.OnOpen then
			-- OnOpen may return a fresh option list (for example the current players).
			local okOpen, fresh = pcall(options.OnOpen)
			if okOpen and type(fresh) == "table" then
				choices = fresh
				stale = true
			end
		end
		if stale and popup then destroyPopup() end
		if not buildPopup() then return end
		open = true
		popup.Visible = true
		overlay.Visible = true
		popup.CanvasPosition = Vector2.new(0, 0)
		updatePopupPosition(true)
		setChevronColor(theme.Accent)
		tween(chevron, 0.12, { Rotation = 180 })
		-- Bring the selected row into view in long lists once the canvas has been laid out.
		task.defer(function()
			if not open or not popup then return end
			for index, choice in ipairs(choices) do
				if selected ~= nil and valueOf(choice) == selected then
					local target = (index - 1) * (rowHeight + 1) - popupHeight / 2 + rowHeight
					popup.CanvasPosition = Vector2.new(0, math.max(0, target))
					break
				end
			end
		end)
	end)

	connect(scope, uis.InputBegan, function(inputObject)
		if not open or not popup then return end
		if inputObject.UserInputType == Enum.UserInputType.Keyboard then
			if inputObject.KeyCode == Enum.KeyCode.Escape then close() end
			return
		end
		if not Components.IsPointerPress(inputObject) then return end
		local point = inputObject.Position
		if not Components.Contains(popup, point) and not Components.Contains(button, point) then close() end
	end)
	connect(scope, button:GetPropertyChangedSignal("AbsolutePosition"), function() updatePopupPosition(false) end)
	connect(scope, button:GetPropertyChangedSignal("AbsoluteSize"), function() updatePopupPosition(false) end)
	connect(scope, button.AncestryChanged, function(_, parentNow)
		if not parentNow then
			close()
			destroyPopup()
		end
	end)
	local camera = workspace.CurrentCamera
	if camera then
		connect(scope, camera:GetPropertyChangedSignal("ViewportSize"), function() updatePopupPosition(false) end)
	end

	return {
		Root = button,
		GetValue = function() return selected end,
		SetValue = function(value)
			selected = value
			button.Text = displayText()
			Components.SetButtonTextColor(button, value ~= nil and theme.Text or theme.Muted)
			stale = true
		end,
		SetOptions = function(list)
			choices = type(list) == "table" and list or {}
			button.Text = displayText()
			if open then
				close()
			end
			stale = true
		end,
		GetOptions = function() return choices end,
		SetEnabled = function(flag)
			active = flag ~= false
			if not active then close() end
			Components.SetButtonEnabled(button, active)
		end,
		Close = close,
		IsOpen = function() return open end,
	}
end

function Components.Section(parent, options)
	options = options or {}
	local theme = Components.Theme
	local root = create("Frame", {
		Name = options.Name or "Section",
		BackgroundTransparency = 1,
		Size = options.Size or UDim2.new(1, 0, 0, options.Description and 42 or 24),
		Parent = parent,
	})
	local mark = create("Frame", {
		Size = UDim2.new(0, 3, 0, 12),
		Position = UDim2.new(0, 0, 0, 5),
		BackgroundColor3 = options.Color or theme.Accent,
		BorderSizePixel = 0,
		Parent = root,
	}, { Components.Corner(Components.Radius.Pill) })
	Components.Label({ Parent = root, Text = string.upper(tostring(options.Title or "SECTION")), Font = Components.Font.Bold, TextSize = 9, TextColor3 = options.Color or theme.Faint, Size = UDim2.new(1, -14, 0, 16), Position = UDim2.new(0, 10, 0, 0) })
	if options.Description then
		Components.Label({ Parent = root, Text = tostring(options.Description), Font = Components.Font.Regular, TextSize = 9, TextColor3 = theme.Muted, Size = UDim2.new(1, -14, 0, 16), Position = UDim2.new(0, 10, 0, 16) })
	end
	return root
end

function Components.Card(parent, options)
	options = options or {}
	local theme = Components.Theme
	local root = create("Frame", {
		Name = options.Name or "Card",
		BackgroundColor3 = options.BackgroundColor3 or theme.Surface2,
		BackgroundTransparency = options.BackgroundTransparency or 0,
		BorderSizePixel = 0,
		Size = options.Size or UDim2.new(1, 0, 0, 70),
		Parent = parent,
	}, { Components.Corner(options.Radius or Components.Radius.Card), Components.Stroke(options.StrokeColor or theme.Border, options.StrokeTransparency == nil and 0.68 or options.StrokeTransparency, 1) })
	local depth = tonumber(Components.Depth) or 0
	if depth > 0 and options.Flat ~= true then
		-- White at the top, slightly darker at the bottom: multiplies whatever the theme's card color is, so it follows every theme.
		local bottom = math.clamp(1 - depth, 0, 1)
		create("UIGradient", { Name = "DepthGradient", Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.new(bottom, bottom, bottom)), Rotation = 90, Parent = root })
	end
	return root
end

function Components.Info(parent, options)
	options = options or {}
	local theme = Components.Theme
	local root = Components.Card(parent, { Name = options.Name or "Info", Size = options.Size or UDim2.new(1, 0, 0, 64), BackgroundColor3 = options.BackgroundColor3 or theme.Surface2 })
	Components.Label({ Parent = root, Text = tostring(options.Title or "INFO"), Font = Components.Font.Bold, TextSize = 9, TextColor3 = options.Color or theme.Text, Size = UDim2.new(1, -24, 0, 17), Position = UDim2.new(0, 12, 0, 8) })
	Components.Label({ Parent = root, Text = tostring(options.Description or ""), Font = Components.Font.Regular, TextSize = 9, TextColor3 = theme.Muted, TextWrapped = true, Size = UDim2.new(1, -24, 0, 30), Position = UDim2.new(0, 12, 0, 27) })
	return root
end

function Components.Status(parent, options)
	options = options or {}
	local theme = Components.Theme
	local tone = options.Tone == "Danger" and theme.Danger or options.Tone == "Warning" and theme.Warning or options.Tone == "Success" and theme.Success or theme.Accent
	local root = create("Frame", {
		Name = options.Name or "Status",
		BackgroundColor3 = tone,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		Size = options.Size or UDim2.new(0, 84, 0, 24),
		Parent = parent,
	}, { Components.Corner(Components.Radius.Pill), Components.Stroke(tone, 0.60, 1) })
	create("Frame", { Size = UDim2.new(0, 6, 0, 6), Position = UDim2.new(0, 9, 0.5, -3), BackgroundColor3 = tone, BorderSizePixel = 0, Parent = root }, { Components.Corner(Components.Radius.Pill) })
	Components.Label({ Parent = root, Text = string.upper(tostring(options.Text or "READY")), Font = Components.Font.Bold, TextSize = 8, TextColor3 = tone, Size = UDim2.new(1, -25, 1, 0), Position = UDim2.new(0, 21, 0, 0) })
	return root
end

function Components.Stat(parent, options)
	options = options or {}
	local theme = Components.Theme
	local root = Components.Card(parent, { Name = options.Name or "Stat", Size = options.Size or UDim2.new(1, 0, 0, 58), BackgroundColor3 = options.BackgroundColor3 or theme.Surface })
	Components.Label({ Parent = root, Text = string.upper(tostring(options.Label or "VALUE")), Font = Components.Font.Bold, TextSize = 8, TextColor3 = theme.Faint, Size = UDim2.new(1, -16, 0, 14), Position = UDim2.new(0, 8, 0, 7) })
	Components.Label({ Parent = root, Text = tostring(options.Value or "0"), Font = Components.Font.Bold, TextSize = 15, TextColor3 = options.ValueColor or theme.Text, Size = UDim2.new(1, -16, 0, 22), Position = UDim2.new(0, 8, 0, 21) })
	return root
end


-- Additional modular controls. Compound controls expose Root plus GetValue/SetValue/SetEnabled.
function Components.TextInput(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local active = options.Enabled ~= false
	local focused = false
	local invalid = false
	local maxLength = tonumber(options.MaxLength)
	local programmatic = false
	local root = Components.Card(parent, {
		Name = options.Name or "TextInput",
		Size = UDim2.new(0, options.Width or 150, 0, options.Height or 30),
		BackgroundColor3 = theme.Surface3,
		StrokeTransparency = 0.45,
		Radius = options.Radius or 6,
	})
	local border = root:FindFirstChildOfClass("UIStroke")
	local clearWidth = options.Clearable and 22 or 0
	local input = create("TextBox", {
		Name = "Input",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 9, 0, 0),
		Size = UDim2.new(1, -(18 + clearWidth), 1, 0),
		Text = tostring(options.Value or ""),
		PlaceholderText = tostring(options.Placeholder or "Enter text..."),
		ClearTextOnFocus = options.ClearTextOnFocus == true,
		TextColor3 = theme.Text,
		PlaceholderColor3 = theme.Faint,
		Font = Components.Font.Regular,
		TextSize = options.TextSize or 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = root,
	})
	local clearButton
	if options.Clearable then
		clearButton = create("TextButton", {
			Name = "Clear",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Size = UDim2.new(0, 22, 1, 0),
			Position = UDim2.new(1, -22, 0, 0),
			Text = "×",
			Font = Components.Font.Bold,
			TextSize = 13,
			TextColor3 = theme.Faint,
			Visible = input.Text ~= "",
			Parent = root,
		})
	end

	local function paintBorder()
		if not border then return end
		local color, alpha = theme.Border, 0.45
		if not active then
			alpha = 0.8
		elseif invalid then
			color, alpha = theme.Danger, 0.15
		elseif focused then
			color, alpha = theme.Accent, 0.15
		end
		tween(border, 0.12, { Color = color, Transparency = alpha })
	end

	local function shake()
		task.spawn(function()
			for _, dx in ipairs({ 4, -4, 3, -3, 0 }) do
				if not input.Parent then return end
				input.Position = UDim2.new(0, 9 + dx, 0, 0)
				task.wait(0.03)
			end
		end)
	end

	local function isValid(text)
		if not options.Validate then return true end
		local ok, result = pcall(options.Validate, text)
		return ok and result ~= false
	end

	connect(scope, input.Focused, function()
		focused = true
		paintBorder()
	end)
	connect(scope, input:GetPropertyChangedSignal("Text"), function()
		if maxLength and #input.Text > maxLength then
			input.Text = string.sub(input.Text, 1, maxLength)
			return
		end
		if clearButton then clearButton.Visible = input.Text ~= "" end
		if programmatic then return end
		if invalid then
			invalid = false
			paintBorder()
		end
		if options.OnInput then pcall(options.OnInput, input.Text) end
	end)
	connect(scope, input.FocusLost, function(enterPressed)
		focused = false
		local text = input.Text
		if options.Trim ~= false then
			local trimmed = string.match(text, "^%s*(.-)%s*$")
			if trimmed ~= text then
				text = trimmed
				input.Text = trimmed
			end
		end
		if isValid(text) then
			invalid = false
			paintBorder()
			if options.OnChanged then pcall(options.OnChanged, text, enterPressed) end
		else
			invalid = true
			paintBorder()
			shake()
		end
	end)
	if clearButton then
		connect(scope, clearButton.Activated, function()
			input.Text = ""
			if options.OnChanged then pcall(options.OnChanged, "", false) end
		end)
	end

	return {
		Root = root,
		Input = input,
		GetValue = function() return input.Text end,
		SetValue = function(value)
			invalid = false
			programmatic = true
			input.Text = tostring(value or "")
			programmatic = false
			paintBorder()
		end,
		SetEnabled = function(flag)
			active = flag ~= false
			input.TextEditable = active
			input.TextTransparency = active and 0 or 0.45
			paintBorder()
		end,
		IsValid = function() return not invalid end,
		Focus = function() if active then input:CaptureFocus() end end,
	}
end

-- Checklist: independently checked items. Items are strings or records
-- { Label = "Shadows", Value = "shadows", Checked = true, Disabled = false }.
-- Options: Columns (1-3), RowHeight, MaxSelected (1 behaves like a radio group), SelectAll (header with ALL / NONE),
-- OnResize(height) when SetItems changes the number of rows.
function Components.Checklist(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local items = options.Items or {}
	local rowHeight = options.RowHeight or 26
	local columns = math.clamp(math.floor(tonumber(options.Columns) or 1), 1, 3)
	local maxSelected = tonumber(options.MaxSelected)
	local showHeader = options.SelectAll == true and (maxSelected == nil or maxSelected > 1)
	local headerHeight = showHeader and 24 or 0
	local active = options.Enabled ~= false
	local values, rows, order = {}, {}, {}
	local counter

	local function keyOf(item, index)
		if type(item) == "table" then
			return tostring(item.Value ~= nil and item.Value or (item.Label ~= nil and item.Label or index))
		end
		return tostring(item)
	end
	local function labelOf(item, key)
		if type(item) == "table" then return tostring(item.Label ~= nil and item.Label or key) end
		return tostring(item)
	end
	local function heightFor(count)
		return headerHeight + math.max(1, math.ceil(count / columns)) * rowHeight
	end

	local root = create("Frame", {
		Name = options.Name or "Checklist",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, options.Width or 160, 0, heightFor(#items)),
		Parent = parent,
	})

	local function countSelected()
		local n = 0
		for _, key in ipairs(order) do
			if values[key] then n += 1 end
		end
		return n
	end
	local function updateCounter()
		if counter then counter.Text = string.format("%d / %d", countSelected(), #order) end
	end

	local function paintRow(key, animate)
		local row = rows[key]
		if not row then return end
		local checked = values[key] == true
		local duration = animate and 0.14 or 0
		local function apply(instance, properties)
			if duration > 0 then tween(instance, duration, properties) else for name, value in pairs(properties) do instance[name] = value end end
		end
		apply(row.Box, { BackgroundColor3 = checked and theme.AccentStrong or theme.Surface })
		apply(row.BoxStroke, { Color = checked and theme.Accent or theme.Border, Transparency = checked and 0.3 or 0.6 })
		if row.TickIcon then row.TickIcon.SetColor(checked and theme.White or theme.Surface) else apply(row.Tick, { TextColor3 = checked and theme.White or theme.Surface }) end
		apply(row.Text, { TextColor3 = (row.Disabled or not active) and theme.Faint or (checked and theme.Text or theme.Muted) })
	end

	local function setChecked(key, checked, emit)
		if values[key] == checked then return end
		if checked and maxSelected then
			if maxSelected == 1 then
				for _, other in ipairs(order) do
					if other ~= key and values[other] then
						values[other] = false
						paintRow(other, true)
					end
				end
			elseif countSelected() >= maxSelected then
				return false
			end
		end
		values[key] = checked
		paintRow(key, true)
		updateCounter()
		if emit and options.OnChanged then pcall(options.OnChanged, table.clone(values), key, checked) end
		return true
	end

	local function setAll(checked)
		for _, key in ipairs(order) do
			local row = rows[key]
			if row and not row.Disabled and values[key] ~= checked then
				if maxSelected and checked and countSelected() >= maxSelected then break end
				values[key] = checked
				paintRow(key, true)
				if options.OnChanged then pcall(options.OnChanged, table.clone(values), key, checked) end
			end
		end
		updateCounter()
	end

	local function build()
		for _, child in ipairs(root:GetChildren()) do child:Destroy() end
		rows, order, counter = {}, {}, nil
		local oldValues = values
		values = {}
		for index, item in ipairs(items) do
			local key = keyOf(item, index)
			order[#order + 1] = key
			local initial
			if oldValues[key] ~= nil then
				initial = oldValues[key]
			elseif type(item) == "table" and item.Checked ~= nil then
				initial = item.Checked == true
			else
				initial = options.Values ~= nil and options.Values[key] == true
			end
			values[key] = initial
		end
		if showHeader then
			local bar = create("Frame", { Name = "Header", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, headerHeight - 2), Parent = root })
			local function chip(text, offsetFromRight, callback)
				local chipButton = Components.Button({
					Parent = bar, Text = text, TextSize = 8, Font = Components.Font.Bold, TextColor3 = theme.Muted,
					Size = UDim2.new(0, 36, 1, -2), Position = UDim2.new(1, -offsetFromRight, 0, 0),
					BackgroundColor3 = theme.Surface3, CornerRadius = 4,
				}, callback, scope)
				return chipButton
			end
			chip("NONE", 36, function() if active then setAll(false) end end)
			chip("ALL", 76, function() if active then setAll(true) end end)
			counter = Components.Label({ Parent = bar, Text = "", Size = UDim2.new(1, -84, 1, 0), TextSize = 9, Font = Components.Font.Bold, TextColor3 = theme.Faint })
		end
		for index, item in ipairs(items) do
			local key = order[index]
			local column = (index - 1) % columns
			local line = math.floor((index - 1) / columns)
			local disabled = type(item) == "table" and item.Disabled == true
			local rowButton = create("TextButton", {
				Name = "Check_" .. tostring(index),
				AutoButtonColor = false,
				Active = not disabled,
				BackgroundColor3 = theme.Surface3,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Text = "",
				Size = UDim2.new(1 / columns, -4, 0, rowHeight - 3),
				Position = UDim2.new(column / columns, 0, 0, headerHeight + line * rowHeight),
				Parent = root,
			}, { Components.Corner(6) })
			local box = create("Frame", {
				Name = "Box",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 6, 0.5, 0),
				Size = UDim2.new(0, 16, 0, 16),
				BackgroundColor3 = theme.Surface,
				BorderSizePixel = 0,
				Parent = rowButton,
			}, { Components.Corner(4), Components.Stroke(theme.Border, 0.6, 1) })
			local tickIcon = Components.CreateIcon and Components.CreateIcon(box, { Name = "Tick", Kind = "check", Size = 12, Color = theme.Surface, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = box.ZIndex + 1 })
			local tick = tickIcon and tickIcon.Root or Components.Label({
				Name = "Tick", Parent = box, Text = "x", Size = UDim2.fromScale(1, 1), TextSize = 11,
				Font = Components.Font.Bold, TextColor3 = theme.Surface, TextXAlignment = Enum.TextXAlignment.Center,
			})
			local text = Components.Label({
				Name = "Text", Parent = rowButton, Text = labelOf(item, key), Position = UDim2.new(0, 30, 0, 0), Size = UDim2.new(1, -36, 1, 0),
				TextSize = options.TextSize or 10, Font = Components.Font.Medium, TextColor3 = theme.Muted, TextTruncate = Enum.TextTruncate.AtEnd,
			})
			rows[key] = { Button = rowButton, Box = box, BoxStroke = box:FindFirstChildOfClass("UIStroke"), Tick = tick, TickIcon = tickIcon, Text = text, Disabled = disabled }
			paintRow(key, false)
			connect(scope, rowButton.MouseEnter, function()
				if active and not disabled then tween(rowButton, 0.10, { BackgroundTransparency = 0.45 }) end
			end)
			connect(scope, rowButton.MouseLeave, function() tween(rowButton, 0.12, { BackgroundTransparency = 1 }) end)
			connect(scope, rowButton.Activated, function()
				if not active or disabled then return end
				setChecked(key, not values[key], true)
			end)
		end
		updateCounter()
		local newHeight = heightFor(#items)
		root.Size = UDim2.new(root.Size.X.Scale, root.Size.X.Offset, 0, newHeight)
		return newHeight
	end
	build()

	return {
		Root = root,
		Height = heightFor(#items),
		GetHeight = function() return heightFor(#items) end,
		GetValue = function() return table.clone(values) end,
		GetSelected = function()
			local list = {}
			for _, key in ipairs(order) do
				if values[key] then list[#list + 1] = key end
			end
			return list
		end,
		SetValue = function(nextValues)
			if type(nextValues) ~= "table" then return end
			for _, key in ipairs(order) do
				if nextValues[key] ~= nil then values[key] = nextValues[key] == true end
				paintRow(key, true)
			end
			updateCounter()
		end,
		SetItems = function(nextItems)
			items = type(nextItems) == "table" and nextItems or {}
			local newHeight = build()
			if options.OnResize then pcall(options.OnResize, newHeight) end
			return newHeight
		end,
		SetEnabled = function(flag)
			active = flag ~= false
			for _, key in ipairs(order) do paintRow(key, true) end
		end,
	}
end

-- Progress: read-only bar. Options: Value, Minimum, Maximum, Color, ShowValue (false hides text),
-- Percent (show 0-100%), Format(value, minimum, maximum) -> text, Indeterminate (looping bar).
function Components.Progress(parent, options)
	options = options or {}
	local theme = Components.Theme
	local minimum, maximum = tonumber(options.Minimum) or 0, tonumber(options.Maximum) or 100
	if maximum <= minimum then maximum = minimum + 1 end
	local value = math.clamp(tonumber(options.Value) or minimum, minimum, maximum)
	local indeterminate = options.Indeterminate == true
	local color = options.Color or theme.Accent
	local root = create("Frame", {
		Name = options.Name or "Progress",
		BackgroundColor3 = theme.Surface3,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Size = UDim2.new(0, options.Width or 120, 0, options.Height or 18),
		Parent = parent,
	}, { Components.Corner(Components.Radius.Pill), Components.Stroke(theme.Border, 0.84, 1) })
	local fill = create("Frame", {
		Name = "Fill",
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Size = UDim2.new((value - minimum) / (maximum - minimum), 0, 1, 0),
		Parent = root,
	}, { Components.Corner(Components.Radius.Pill) })
	local text = Components.Label({
		Parent = root,
		Text = "",
		Size = UDim2.new(1, -8, 1, 0),
		Position = UDim2.new(0, 4, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Components.Font.Bold,
		TextSize = 8,
		TextColor3 = theme.Text,
		ZIndex = 3,
	})
	local loop

	local function describe()
		if options.ShowValue == false or indeterminate then return "" end
		if options.Format then
			local ok, result = pcall(options.Format, value, minimum, maximum)
			if ok and result ~= nil then return tostring(result) end
		end
		if options.Percent then
			return tostring(math.floor((value - minimum) / (maximum - minimum) * 100 + 0.5)) .. "%"
		end
		return Components.FormatNumber(value, options.Decimals or Components.DecimalsOf(options.Step), options.Suffix)
	end

	local function stopLoop()
		if loop then pcall(function() loop:Cancel() end); loop = nil end
	end
	local function startLoop()
		stopLoop()
		fill.Size = UDim2.new(0.35, 0, 1, 0)
		fill.Position = UDim2.new(-0.35, 0, 0, 0)
		loop = game:GetService("TweenService"):Create(fill, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, false), { Position = UDim2.new(1, 0, 0, 0) })
		loop:Play()
	end
	root.Destroying:Connect(stopLoop)

	local function setValue(nextValue, animate)
		value = math.clamp(tonumber(nextValue) or minimum, minimum, maximum)
		local size = UDim2.new((value - minimum) / (maximum - minimum), 0, 1, 0)
		if not indeterminate then
			if animate then tween(fill, 0.2, { Size = size }) else fill.Size = size end
		end
		text.Text = describe()
	end

	if indeterminate then startLoop() end
	text.Text = describe()
	return {
		Root = root,
		Fill = fill,
		GetValue = function() return value end,
		SetValue = setValue,
		SetColor = function(nextColor) tween(fill, 0.15, { BackgroundColor3 = nextColor }) end,
		SetIndeterminate = function(flag)
			flag = flag == true
			if flag == indeterminate then return end
			indeterminate = flag
			if flag then
				startLoop()
			else
				stopLoop()
				fill.Position = UDim2.new()
				setValue(value, false)
			end
			text.Text = describe()
		end,
		SetEnabled = function() end,
	}
end

-- ActionButton: label on the left, button on the right. Options: Label, ButtonLabel, ButtonWidth, Variant colors via ButtonColor.
function Components.ActionButton(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local buttonWidth = options.ButtonWidth or 58
	local root = create("Frame", {
		Name = options.Name or "ActionButton",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, options.Width or 150, 0, options.Height or 32),
		Parent = parent,
	})
	local action = Components.Button({
		Parent = root,
		Position = UDim2.new(1, -buttonWidth, 0, 0),
		Size = UDim2.new(0, buttonWidth, 1, 0),
		Text = options.ButtonLabel or "APPLY",
		TextSize = 9,
		TextColor3 = options.ButtonTextColor or theme.White,
		BackgroundColor3 = options.ButtonColor or theme.AccentStrong,
		HoverColor = options.ButtonHoverColor or theme.Accent,
		CornerRadius = 5,
	}, function()
		if options.OnClick then pcall(options.OnClick, options.GetValue and options.GetValue()) end
	end, scope)
	local label = Components.Label({
		Parent = root,
		Text = tostring(options.Label or "Action"),
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, -buttonWidth - 8, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 10,
		TextColor3 = theme.Text,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	return {
		Root = root,
		Button = action,
		Label = label,
		SetLabel = function(text) label.Text = tostring(text) end,
		SetButtonLabel = function(text) action.Text = tostring(text) end,
		SetEnabled = function(flag) Components.SetButtonEnabled(action, flag ~= false) end,
		GetValue = function() return nil end,
		SetValue = function() end,
	}
end

return Components
