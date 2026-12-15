-- UI/Controls: renderer-independent control factory. Features declare `UI = { Control = "Slider", ... }`;
-- every style calls Controls.Render and Controls.Place, so a control written (or registered) once works in
-- Classic, Modern and Mobile. Controls are presentation only: validation and lifecycle stay with features.
--
-- Handle contract returned by Render (always a table, never a bare Instance):
--   Root, Width, Height, Layout ("Inline" | "Stack"), FlexWidth, Kind,
--   GetValue(), SetValue(value, animate) [silent], SetEnabled(flag), OnHeightChanged (set by the style)
-- Common UI fields for every control: Name, Layout ("Inline" | "Stack" | "Auto"), Width, Height, StatePath,
--   OnChanged, OnReady(handle), Source (function returning the live value) + Refresh (seconds),
--   Disabled / Enabled / EnabledPath (+ EnabledValue).
local ctx = ...
local Components = ctx.Require("UI/Components")
local Widgets = ctx.Require("UI/Widgets")

local Controls = {}
Controls.ApiVersion = 1

local specs, aliases, warned = {}, {}, {}

local DEFAULT_METRICS = {
	Height = 30, MaxInline = 150, Slider = 120, Dropdown = 126, Keybind = 88, Button = 104, TextInput = 150,
	Number = 96, Stepper = 112, Segment = 54, ColorPicker = 98, Progress = 120, Label = 130, StatusWidth = 94,
	Toggle = 54, ToggleHeight = 30, ButtonTextSize = 9, Readout = 40,
}

local function callback(jk, ui, key, ...)
	local fn = ui[key]
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, ...)
	if not ok and jk and jk.Log then
		jk.Log:Warn("UI", "%s callback failed: %s", key, tostring(err))
	end
end

local function same(a, b, depth)
	if a == b then return true end
	if type(a) == "table" and type(b) == "table" and (depth or 0) < 4 then
		for key, value in pairs(a) do
			if not same(value, b[key], (depth or 0) + 1) then return false end
		end
		for key in pairs(b) do
			if a[key] == nil then return false end
		end
		return true
	end
	return false
end

function Controls.Register(name, spec)
	assert(type(name) == "string" and type(spec) == "table" and type(spec.Build) == "function", "Controls.Register(name, { Build = function(c) ... end })")
	specs[name] = spec
	aliases[string.lower(name)] = name
	for _, alias in ipairs(spec.Aliases or {}) do
		aliases[string.lower(alias)] = name
	end
end

function Controls.Has(name)
	return aliases[string.lower(tostring(name))] ~= nil
end

function Controls.List()
	local names = {}
	for name in pairs(specs) do names[#names + 1] = name end
	table.sort(names)
	return names
end

Controls.DefaultMetrics = DEFAULT_METRICS

local function newFrame(c, name, width, height)
	return Components.New("Frame", {
		Name = name, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.new(0, width, 0, height), Parent = c.Parent,
	})
end

local function badge(parent, metrics, text, tone)
	return Widgets.Badge(parent, { Text = text, Tone = tone, Size = UDim2.new(0, metrics.StatusWidth, 0, metrics.Height) })
end

-- ---------------------------------------------------------------------------------------------------
-- Render
-- ---------------------------------------------------------------------------------------------------
function Controls.Render(request)
	local info = request.Info or {}
	local sourceUI = type(request.UI) == "table" and request.UI or (type(info.UI) == "table" and info.UI or {})
	-- Preview_28's Controls Lab used Poll/PollInterval, ValueSuffix, and predicate-based Enabled.
	-- Normalize those fields without mutating the feature declaration, so the expanded API remains intact.
	local ui = table.clone(sourceUI)
	if ui.Source == nil and type(ui.Poll) == "function" then ui.Source = ui.Poll end
	if ui.Refresh == nil and ui.PollInterval ~= nil then ui.Refresh = ui.PollInterval end
	if ui.Suffix == nil and ui.ValueSuffix ~= nil then ui.Suffix = ui.ValueSuffix end
	if tostring(ui.Control or "") == "TextInput" and ui.Numeric == true then
		ui.Control = "NumberInput"
		if ui.Integer == true then ui.Decimals = 0 end
	end
	local jk, scope, parent = request.Jkrouzt, request.Scope, request.Parent
	local metrics = {}
	for key, value in pairs(DEFAULT_METRICS) do metrics[key] = value end
	for key, value in pairs(request.Metrics or {}) do metrics[key] = value end

	if request.Available == false then
		local handle = badge(parent, metrics, info.Availability or "UNAVAILABLE", info.Availability == "Failed" and "Danger" or "Warning")
		handle.Width, handle.Height, handle.Layout, handle.Kind, handle.Type = metrics.StatusWidth, metrics.Height, "Inline", "Status", "Status"
		return handle, "Status"
	end

	local requested = tostring(ui.Control or "Toggle")
	local name = aliases[string.lower(requested)]
	if not name then
		if not warned[requested] and jk and jk.Log then
			warned[requested] = true
			jk.Log:Warn("UI", "unknown control '%s' on '%s'; falling back to Toggle", requested, tostring(info.Name))
		end
		name = "Toggle"
	end
	local spec = specs[name]
	local state = jk and jk.State
	local path = type(ui.StatePath) == "string" and ui.StatePath ~= "" and ui.StatePath or nil

	local c = {
		Name = name, UI = ui, Info = info, Parent = parent, Scope = scope, Jkrouzt = jk, Registry = request.Registry,
		Metrics = metrics, Theme = Components.Theme, Path = path, State = state, Depth = request.Depth or 0,
		Layout = ui.Layout or spec.Layout or "Inline",
		UserInputService = (jk and jk.Services and jk.Services.UserInputService) or game:GetService("UserInputService"),
	}
	function c.W(key, default)
		local width = ui.Width or metrics[key] or default
		if c.Layout == "Inline" and metrics.MaxInline then width = math.min(width, metrics.MaxInline) end
		return width
	end
	function c.H(default) return ui.Height or metrics.Height or default end
	function c.Peek(default)
		if path and state then
			local value = state:Get(path)
			if value ~= nil then return value end
		end
		return default
	end
	function c.Initial(default)
		if not (path and state) then return default end
		local current = state:Get(path)
		if current == nil and default ~= nil then
			state:Set(path, default)
			return default
		end
		if current == nil then return default end
		return current
	end
	function c.Write(value)
		if path and state then state:Set(path, value) end
	end
	function c.Notify(key, ...) callback(jk, ui, key, ...) end
	function c.Text(default)
		local text = ui.Text
		if type(text) == "function" then
			local ok, result = pcall(text)
			return ok and result ~= nil and tostring(result) or tostring(default or "")
		end
		return text ~= nil and tostring(text) or tostring(default or "")
	end
	function c.Connect(signal, fn)
		if scope and scope.Connect then scope:Connect(signal, fn) else signal:Connect(fn) end
	end
	function c.Cleanup(fn)
		if scope and scope.OnCleanup then scope:OnCleanup(fn) end
	end
	function c.Delay(seconds, fn)
		if scope and scope.Delay then return scope:Delay(seconds, fn) end
		return task.delay(seconds, fn)
	end
	function c.Spawn(fn)
		if scope and scope.Spawn then return scope:Spawn(fn) end
		return task.spawn(fn)
	end
	function c.Watch(fn)
		if not (path and state) then return end
		c.Cleanup(state:Subscribe(path, function(value) fn(value) end))
	end
	function c.Resize(height, skipSize)
		local handle = c.Handle
		if not handle then
			c.PendingHeight = height
			return
		end
		handle.Height = height
		if not skipSize and handle.Root then
			handle.Root.Size = UDim2.new(handle.Root.Size.X.Scale, handle.Root.Size.X.Offset, 0, height)
		end
		if handle.OnHeightChanged then pcall(handle.OnHeightChanged, height) end
	end

	-- Build; anything half-created by a failing control is removed so a bad declaration never leaves debris.
	local before = {}
	for _, child in ipairs(parent:GetChildren()) do before[child] = true end
	local ok, built = pcall(spec.Build, c)
	local handle
	if ok then
		if typeof(built) == "Instance" then built = { Root = built } end
		if type(built) == "table" and typeof(built.Root) == "Instance" and built.Root:IsA("GuiObject") then handle = built end
	end
	if not handle then
		for _, child in ipairs(parent:GetChildren()) do
			if not before[child] then child:Destroy() end
		end
		if jk and jk.Log then jk.Log:Warn("UI", "control '%s' on '%s' failed: %s", name, tostring(info.Name), tostring(ok and "no GuiObject returned" or built)) end
		handle = badge(parent, metrics, "ERROR", "Danger")
		handle.Width, handle.Height, handle.Layout, handle.Kind, handle.Type = metrics.StatusWidth, metrics.Height, "Inline", "Status", "Status"
		return handle, "Status"
	end

	c.Handle = handle
	handle.Type = name
	handle.Kind = handle.Kind or name
	handle.GetValue = handle.GetValue or function() return nil end
	handle.SetValue = handle.SetValue or function() end
	handle.SetEnabled = handle.SetEnabled or function() end
	local root = handle.Root
	handle.Width = handle.Width or root.Size.X.Offset
	handle.Height = c.PendingHeight or handle.Height or root.Size.Y.Offset
	local layout = c.Layout
	if layout == "Auto" then
		layout = handle.Width > metrics.MaxInline and "Stack" or "Inline"
	end
	handle.Layout = layout
	handle.FlexWidth = spec.FlexWidth == true

	if not spec.ManualSync and path and state then
		c.Watch(function(value)
			if value == nil then return end
			if not same(handle.GetValue(), value) then handle.SetValue(value, true) end
		end)
	end

	local source = ui.Source
	if source == nil and type(ui.Text) == "function" and spec.TextSource then source = ui.Text end
	if type(source) == "function" then
		local interval = math.max(0.1, tonumber(ui.Refresh) or 1)
		local alive = true
		c.Cleanup(function() alive = false end)
		local function pull()
			local okPull, a, b = pcall(source)
			if okPull and a ~= nil then
				handle.SetValue(a, false, b)
				if typeof(b) == "Color3" and type(handle.SetColor) == "function" then handle.SetColor(b) end
			end
		end
		pull()
		c.Spawn(function()
			while alive and root.Parent do
				task.wait(interval)
				if alive and root.Parent then pull() end
			end
		end)
	end

	local function resolveEnabled()
		if ui.Disabled == true or ui.Enabled == false then return false end
		if type(ui.Enabled) == "function" then
			local okEnabled, enabled = pcall(ui.Enabled)
			return okEnabled and enabled == true
		end
		if ui.EnabledPath and state then
			local value = state:Get(ui.EnabledPath)
			if ui.EnabledValue ~= nil then return value == ui.EnabledValue end
			return value ~= nil and value ~= false
		end
		return true
	end
	if ui.Disabled == true or ui.Enabled == false or type(ui.Enabled) == "function" or ui.EnabledPath then
		handle.SetEnabled(resolveEnabled())
		if ui.EnabledPath and state then
			c.Cleanup(state:Subscribe(ui.EnabledPath, function() handle.SetEnabled(resolveEnabled()) end))
		end
		if type(ui.Enabled) == "function" then
			local alive = true
			c.Cleanup(function() alive = false end)
			c.Spawn(function()
				while alive and root.Parent do
					task.wait(math.max(0.1, tonumber(ui.PollInterval or ui.Refresh) or 0.5))
					if alive and root.Parent then handle.SetEnabled(resolveEnabled()) end
				end
			end)
		end
	end

	if type(ui.OnReady) == "function" then callback(jk, ui, "OnReady", handle) end
	return handle, handle.Type
end

-- ---------------------------------------------------------------------------------------------------
-- Place: positions a rendered handle inside a style's feature row. Styles only describe their geometry.
-- opts = { BaseHeight, HeaderHeight, PadX, PadRight, InlineRight, InlineYOffset, InlinePad, StackGap,
--          StackBottom, TitleInset, Title, Description }
-- ---------------------------------------------------------------------------------------------------
function Controls.Place(handle, row, opts)
	local root = handle.Root
	local rowSize = row.Size
	local function layout()
		local height
		if handle.Layout == "Stack" then
			root.AnchorPoint = Vector2.new(0, 0)
			root.Position = UDim2.new(0, opts.PadX, 0, opts.HeaderHeight + opts.StackGap)
			if handle.FlexWidth then
				root.Size = UDim2.new(1, -(opts.PadX + opts.PadRight), 0, handle.Height)
			end
			height = opts.HeaderHeight + opts.StackGap + handle.Height + opts.StackBottom
		else
			root.AnchorPoint = Vector2.new(1, 0.5)
			root.Position = UDim2.new(1, -opts.InlineRight, 0.5, opts.InlineYOffset or 0)
			height = math.max(opts.BaseHeight, handle.Height + 2 * (opts.InlinePad or 12))
			local inset = math.max(opts.TitleInset or 0, handle.Width + opts.InlineRight + 12)
			if opts.Title then opts.Title.Size = UDim2.new(1, -inset, 0, opts.Title.Size.Y.Offset) end
			if opts.Description then opts.Description.Size = UDim2.new(1, -inset, 0, opts.Description.Size.Y.Offset) end
		end
		row.Size = UDim2.new(rowSize.X.Scale, rowSize.X.Offset, 0, math.max(opts.BaseHeight, height))
	end
	layout()
	handle.OnHeightChanged = layout
	return row.Size.Y.Offset
end

-- ---------------------------------------------------------------------------------------------------
-- Built-in controls
-- ---------------------------------------------------------------------------------------------------
Controls.Register("Toggle", {
	Aliases = { "Switch" },
	Layout = "Inline",
	ManualSync = true,
	Build = function(c)
		local ui, info, registry = c.UI, c.Info, c.Registry
		local bound = c.Path ~= nil
		local initial
		if bound then initial = c.Initial(ui.Value == true) == true else initial = info.Enabled == true end
		local handle = Components.Toggle(c.Parent, {
			Name = ui.Name, Value = initial, Width = ui.Width or c.Metrics.Toggle, Height = ui.Height or c.Metrics.ToggleHeight, Enabled = true,
			OnChanged = function(nextValue)
				if bound then
					c.Write(nextValue)
				else
					local latest = registry and info.Name and registry:Describe(info.Name)
					if latest and latest.Availability == "Available" then
						local okSet, reason = registry:SetEnabled(info.Name, nextValue)
						if not okSet and c.Jkrouzt then c.Jkrouzt.Log:Warn("UI", "%s", tostring(reason)) end
					end
				end
				c.Notify("OnChanged", nextValue)
			end,
		}, c.Scope)
		-- Registry toggles mirror the feature's Enabled flag; a StatePath toggle is a plain boolean setting.
		handle.Kind = bound and "SettingToggle" or "Toggle"
		handle.RegistryBound = not bound
		if bound then
			c.Watch(function(value)
				if value ~= nil and (value == true) ~= handle.GetValue() then handle.SetValue(value == true, true) end
			end)
		end
		return handle
	end,
})

local function buttonVariant(theme, variant)
	if variant == "Primary" then
		return { BackgroundColor3 = theme.AccentStrong, HoverColor = theme.Accent, TextColor3 = theme.White }
	elseif variant == "Danger" then
		return { BackgroundColor3 = theme.Surface3, HoverColor = theme.Surface4, TextColor3 = theme.Danger, StrokeColor = theme.Danger, StrokeTransparency = 0.45 }
	elseif variant == "Success" then
		return { BackgroundColor3 = theme.Surface3, HoverColor = theme.Surface4, TextColor3 = theme.Success, StrokeColor = theme.Success, StrokeTransparency = 0.45 }
	elseif variant == "Ghost" then
		return { BackgroundColor3 = theme.Surface, HoverColor = theme.Surface3, TextColor3 = theme.Muted, StrokeTransparency = 0.9 }
	end
	return { BackgroundColor3 = theme.Surface3, HoverColor = theme.Surface4, TextColor3 = theme.Text }
end

-- Button: Label, OnClick, Variant (Primary | Danger | Success | Ghost), Confirm (+ ConfirmLabel) for a
-- two-step press, Cooldown (seconds) to ignore repeat presses.
Controls.Register("Button", {
	Aliases = { "Action" },
	Layout = "Inline",
	Build = function(c)
		local ui, theme = c.UI, c.Theme
		local label = tostring(ui.Label or ui.Text or "RUN")
		local look = buttonVariant(theme, ui.Variant)
		local enabledFlag, armed, cooling = true, false, false
		local button, handle
		local function resetLabel()
			if button.Parent and not cooling then
				button.Text = label
				Components.SetButtonTextColor(button, look.TextColor3)
			end
		end
		local function disarm()
			if not armed then return end
			armed = false
			resetLabel()
		end
		local function startCooldown(seconds)
			cooling = true
			Components.SetButtonEnabled(button, false)
			c.Spawn(function()
				local remaining = seconds
				while remaining > 0 and button.Parent do
					button.Text = string.format("%ds", math.ceil(remaining))
					task.wait(0.25)
					remaining -= 0.25
				end
				cooling = false
				if button.Parent then
					button.Text = label
					Components.SetButtonEnabled(button, enabledFlag)
				end
			end)
		end
		local props = {
			Name = ui.Name or "Action", Size = UDim2.fromOffset(c.W("Button", 104), c.H(30)), Text = label,
			TextSize = c.Metrics.ButtonTextSize, Parent = c.Parent,
		}
		for key, value in pairs(look) do props[key] = value end
		button = Components.Button(props, function()
			if cooling then return end
			if ui.Confirm and not armed then
				armed = true
				button.Text = tostring(ui.ConfirmLabel or "SURE?")
				button.TextColor3 = theme.Warning
				c.Delay(2.5, disarm)
				return
			end
			disarm()
			c.Notify("OnClick", handle)
			if tonumber(ui.Cooldown) and ui.Cooldown > 0 then startCooldown(ui.Cooldown) end
		end, c.Scope)
		handle = {
			Root = button,
			SetLabel = function(text)
				label = tostring(text)
				resetLabel()
			end,
			SetEnabled = function(flag)
				enabledFlag = flag ~= false
				if not cooling then Components.SetButtonEnabled(button, enabledFlag) end
			end,
		}
		return handle
	end,
})

-- ActionButton: descriptive text plus a button. Text, ButtonLabel, OnClick, ButtonWidth.
Controls.Register("ActionButton", {
	Layout = "Auto",
	FlexWidth = true,
	Build = function(c)
		local ui, info = c.UI, c.Info
		local handle = Components.ActionButton(c.Parent, {
			Name = ui.Name, Label = ui.Text or ui.Label or info.Name, ButtonLabel = ui.ButtonLabel or "APPLY", ButtonWidth = ui.ButtonWidth,
			Width = c.W("TextInput", 150), Height = c.H(30),
			OnClick = function() c.Notify("OnClick", c.Handle) end,
		}, c.Scope)
		return handle
	end,
})

-- Slider: Minimum, Maximum, Step, Value, StatePath, Suffix, Decimals, Format(value), ShowValue (default true),
-- Default (tap the readout to reset), OnChanged (live), OnCommit (on release).
Controls.Register("Slider", {
	Layout = "Inline",
	FlexWidth = true,
	Build = function(c)
		local ui, theme = c.UI, c.Theme
		local minimum, maximum = tonumber(ui.Minimum) or 0, tonumber(ui.Maximum) or 100
		local decimals = ui.Decimals or Components.DecimalsOf(ui.Step)
		local showValue = ui.ShowValue ~= false
		local readoutWidth = showValue and (ui.ReadoutWidth or c.Metrics.Readout) or 0
		local total, height = c.W("Slider", 120), c.H(30)
		local wrapper = newFrame(c, ui.Name or "Slider", total, height)
		local readout
		local function format(number)
			if type(ui.Format) == "function" then
				local okFormat, text = pcall(ui.Format, number)
				if okFormat and text ~= nil then return tostring(text) end
			end
			return Components.FormatNumber(number, decimals, ui.Suffix)
		end
		local slider = Components.Slider(wrapper, {
			Value = tonumber(c.Initial(ui.Value or minimum)) or minimum, Minimum = minimum, Maximum = maximum, Step = ui.Step,
			Width = total, Height = height, UserInputService = c.UserInputService,
			OnChanged = function(value)
				if readout then
					readout.Text = format(value)
					readout.TextColor3 = theme.Accent
				end
				c.Write(value)
				c.Notify("OnChanged", value)
			end,
			OnCommit = function(value)
				if readout then readout.TextColor3 = theme.Muted end
				c.Notify("OnCommit", value)
			end,
		}, c.Scope)
		slider.Root.Size = UDim2.new(1, -(readoutWidth + (showValue and 6 or 0)), 1, 0)
		if showValue then
			readout = Components.New("TextButton", {
				Name = "Readout", AutoButtonColor = false, Active = ui.Default ~= nil, BackgroundTransparency = 1,
				Size = UDim2.new(0, readoutWidth, 1, 0), Position = UDim2.new(1, -readoutWidth, 0, 0), Text = format(slider.GetValue()),
				Font = Components.Font.Bold, TextSize = 9, TextColor3 = theme.Muted, TextXAlignment = Enum.TextXAlignment.Right, Parent = wrapper,
			})
			if ui.Default ~= nil then
				c.Connect(readout.Activated, function()
					slider.SetValue(ui.Default, true)
					local value = slider.GetValue()
					readout.Text = format(value)
					c.Write(value)
					c.Notify("OnChanged", value)
					c.Notify("OnCommit", value)
				end)
			end
		end
		return {
			Root = wrapper, Width = total, Height = height,
			GetValue = slider.GetValue,
			SetValue = function(value, animate)
				slider.SetValue(value, animate)
				if readout then readout.Text = format(slider.GetValue()) end
			end,
			SetEnabled = function(flag)
				slider.SetEnabled(flag)
				if readout then readout.TextColor3 = flag ~= false and theme.Muted or theme.Faint end
			end,
		}
	end,
})

-- RangeSlider: Minimum, Maximum, Step, MinGap, Low, High; state value is { Min = n, Max = n }.
-- OnChanged(low, high), OnCommit(low, high).
Controls.Register("RangeSlider", {
	Aliases = { "Range" },
	Layout = "Auto",
	FlexWidth = true,
	Build = function(c)
		local ui, theme = c.UI, c.Theme
		local minimum, maximum = tonumber(ui.Minimum) or 0, tonumber(ui.Maximum) or 100
		local decimals = ui.Decimals or Components.DecimalsOf(ui.Step)
		local showValue = ui.ShowValue ~= false
		local readoutWidth = showValue and (ui.ReadoutWidth or 76) or 0
		local total, height = c.W("TextInput", 170), c.H(30)
		local wrapper = newFrame(c, ui.Name or "RangeSlider", total, height)
		local stored = c.Initial({ Min = ui.Low or minimum, Max = ui.High or maximum })
		local readout
		local function text(low, high)
			return Components.FormatNumber(low, decimals, ui.Suffix) .. " – " .. Components.FormatNumber(high, decimals, ui.Suffix)
		end
		local slider = Widgets.RangeSlider(wrapper, {
			Minimum = minimum, Maximum = maximum, Step = ui.Step, MinGap = ui.MinGap, UserInputService = c.UserInputService,
			Low = type(stored) == "table" and (stored.Min or stored.Low) or minimum, High = type(stored) == "table" and (stored.Max or stored.High) or maximum,
			Width = total, Height = height,
			OnChanged = function(low, high)
				if readout then readout.Text = text(low, high) end
				c.Write({ Min = low, Max = high })
				c.Notify("OnChanged", low, high)
			end,
			OnCommit = function(low, high) c.Notify("OnCommit", low, high) end,
		}, c.Scope)
		slider.Root.Size = UDim2.new(1, -(readoutWidth + (showValue and 6 or 0)), 1, 0)
		if showValue then
			local low, high = slider.GetRange()
			readout = Components.Label({
				Parent = wrapper, Name = "Readout", Text = text(low, high), Font = Components.Font.Bold, TextSize = 9, TextColor3 = theme.Muted,
				Size = UDim2.new(0, readoutWidth, 1, 0), Position = UDim2.new(1, -readoutWidth, 0, 0), TextXAlignment = Enum.TextXAlignment.Right,
			})
		end
		return {
			Root = wrapper, Width = total, Height = height,
			GetValue = slider.GetValue,
			SetValue = function(value, animate)
				slider.SetValue(value, animate)
				if readout then
					local low, high = slider.GetRange()
					readout.Text = text(low, high)
				end
			end,
			SetEnabled = slider.SetEnabled,
		}
	end,
})

Controls.Register("Stepper", {
	Layout = "Inline",
	Build = function(c)
		local ui = c.UI
		local minimum = tonumber(ui.Minimum) or 0
		local handle = Widgets.Stepper(c.Parent, {
			Name = ui.Name, Value = tonumber(c.Initial(ui.Value or minimum)) or minimum, Minimum = minimum, Maximum = ui.Maximum, Step = ui.Step,
			Decimals = ui.Decimals, Suffix = ui.Suffix, Format = ui.Format, Wrap = ui.Wrap, Width = c.W("Stepper", 112), Height = c.H(30),
			OnChanged = function(value)
				c.Write(value)
				c.Notify("OnChanged", value)
			end,
		}, c.Scope)
		return handle
	end,
})

Controls.Register("NumberInput", {
	Aliases = { "Number" },
	Layout = "Inline",
	Build = function(c)
		local ui = c.UI
		local handle = Widgets.NumberInput(c.Parent, {
			Name = ui.Name, Value = tonumber(c.Initial(ui.Value or ui.Minimum or 0)), Minimum = ui.Minimum, Maximum = ui.Maximum, Step = ui.Step,
			Decimals = ui.Decimals, Suffix = ui.Suffix, Format = ui.Format, Width = c.W("Number", 96), Height = c.H(30),
			OnChanged = function(value)
				c.Write(value)
				c.Notify("OnChanged", value)
			end,
		}, c.Scope)
		return handle
	end,
})

-- TextInput: Value, Placeholder, MaxLength, Validate(text) -> boolean, Clearable, Trim (default true),
-- OnChanged(text, enterPressed) on commit, OnInput(text) while typing.
Controls.Register("TextInput", {
	Aliases = { "Input", "Text" },
	Layout = "Auto",
	FlexWidth = true,
	Build = function(c)
		local ui = c.UI
		local handle = Components.TextInput(c.Parent, {
			Name = ui.Name, Value = tostring(c.Initial(ui.Value or "")), Placeholder = ui.Placeholder, MaxLength = ui.MaxLength,
			Validate = ui.Validate, Clearable = ui.Clearable, Trim = ui.Trim, Width = c.W("TextInput", 150), Height = c.H(30),
			OnInput = ui.OnInput,
			OnChanged = function(text, enterPressed)
				c.Write(text)
				c.Notify("OnChanged", text, enterPressed)
			end,
		}, c.Scope)
		return handle
	end,
})

-- Dropdown: Options (list, records { Label, Value }, or a function evaluated on render and every open),
-- Value, Placeholder, Searchable, EmptyText, OnChanged(value, index).
Controls.Register("Dropdown", {
	Aliases = { "Select" },
	Layout = "Inline",
	Build = function(c)
		local ui = c.UI
		local function resolve()
			local list = ui.Options
			if type(list) == "function" then
				local okList, result = pcall(list)
				return okList and type(result) == "table" and result or {}
			end
			return type(list) == "table" and list or {}
		end
		local handle = Components.Dropdown(c.Parent, {
			Name = ui.Name, Value = c.Initial(ui.Value), Placeholder = ui.Placeholder, Options = resolve(),
			OnOpen = type(ui.Options) == "function" and resolve or nil, Searchable = ui.Searchable, EmptyText = ui.EmptyText,
			MaxPopupHeight = ui.MaxPopupHeight, Width = c.W("Dropdown", 126), Height = c.H(30), UserInputService = c.UserInputService,
			OnChanged = function(value, index)
				c.Write(value)
				c.Notify("OnChanged", value, index)
			end,
		}, c.Scope)
		return handle
	end,
})

-- Segmented: 2-5 short options as a pill group. Options (values or records), Value, SegmentWidth.
Controls.Register("Segmented", {
	Aliases = { "Tabs", "Radio" },
	Layout = "Auto",
	FlexWidth = true,
	Build = function(c)
		local ui = c.UI
		local list = type(ui.Options) == "function" and select(2, pcall(ui.Options)) or ui.Options
		if type(list) ~= "table" then list = {} end
		local first = list[1]
		if type(first) == "table" then first = first.Value ~= nil and first.Value or first.Label end
		local handle = Widgets.Segmented(c.Parent, {
			Name = ui.Name, Options = list, Value = c.Initial(ui.Value ~= nil and ui.Value or first),
			SegmentWidth = ui.SegmentWidth or c.Metrics.Segment, Width = ui.Width, Height = c.H(30),
			OnChanged = function(value, index)
				c.Write(value)
				c.Notify("OnChanged", value, index)
			end,
		}, c.Scope)
		return handle
	end,
})

-- Checklist: Items (strings or { Label, Value, Checked, Disabled }), Values, Columns, RowHeight, MaxSelected,
-- SelectAll. State value is a { [key] = boolean } table. OnChanged(values, changedKey, checked).
Controls.Register("Checklist", {
	Aliases = { "Checkboxes", "Multi" },
	Layout = "Stack",
	FlexWidth = true,
	Build = function(c)
		local ui = c.UI
		local items = ui.Items
		if type(items) == "function" then
			local okItems, result = pcall(items)
			items = okItems and result or {}
		end
		local stored = c.Peek(nil)
		local handle = Components.Checklist(c.Parent, {
			Name = ui.Name, Items = type(items) == "table" and items or {}, Values = type(stored) == "table" and stored or ui.Values,
			Width = ui.Width or 160, RowHeight = ui.RowHeight, Columns = ui.Columns, MaxSelected = ui.MaxSelected, SelectAll = ui.SelectAll,
			TextSize = ui.TextSize, OnResize = c.Resize,
			OnChanged = function(values, key, checked)
				c.Write(values)
				c.Notify("OnChanged", values, key, checked)
			end,
		}, c.Scope)
		if c.Path and stored == nil then c.Write(handle.GetValue()) end
		return handle
	end,
})

-- Keybind: Value (KeyCode name), OnChanged(keyCode). Backspace/Delete clears (KeyCode.Unknown, state "None").
Controls.Register("Keybind", {
	Aliases = { "Key" },
	Layout = "Inline",
	Build = function(c)
		local ui = c.UI
		local handle = Components.Keybind(c.Parent, {
			Name = ui.Name, Value = c.Initial(ui.Value or "None"), Width = c.W("Keybind", 88), Height = c.H(30),
			AllowClear = ui.AllowClear, UserInputService = c.UserInputService,
			OnChanged = function(keyCode)
				local keyName = keyCode.Name
				if keyName == "Unknown" then keyName = "None" end
				c.Write(keyName)
				c.Notify("OnChanged", keyCode)
			end,
		}, c.Scope)
		return handle
	end,
})

-- ColorPicker: Value ("#RRGGBB"), Presets, OnChanged(color3, hex) live, OnCommit(color3, hex) on release.
Controls.Register("ColorPicker", {
	Aliases = { "Color" },
	Layout = "Inline",
	Build = function(c)
		local ui, theme = c.UI, c.Theme
		local startHex = Widgets.ColorToHex(Widgets.HexToColor(ui.Value) or theme.Accent)
		local handle = Widgets.ColorPicker(c.Parent, {
			Name = ui.Name, Value = c.Initial(startHex), Presets = ui.Presets, Width = c.W("ColorPicker", 98), Height = c.H(30),
			UserInputService = c.UserInputService,
			OnChanged = function(color, hex)
				c.Write(hex)
				c.Notify("OnChanged", color, hex)
			end,
			OnCommit = function(color, hex) c.Notify("OnCommit", color, hex) end,
		}, c.Scope)
		return handle
	end,
})

-- Progress (read-only): Value, Minimum, Maximum, Color, Percent, Format, Suffix, Decimals, ShowValue,
-- Indeterminate. Drive it with StatePath, Source (+ Refresh) or handle.SetValue from OnReady.
Controls.Register("Progress", {
	Layout = "Auto",
	FlexWidth = true,
	Build = function(c)
		local ui = c.UI
		local handle = Components.Progress(c.Parent, {
			Name = ui.Name, Value = tonumber(c.Peek(ui.Value or ui.Minimum or 0)) or 0, Minimum = ui.Minimum, Maximum = ui.Maximum,
			Width = c.W("Progress", 120), Height = ui.Height or 18, Color = ui.Color, ShowValue = ui.ShowValue, Percent = ui.Percent,
			Format = ui.Format, Suffix = ui.Suffix, Decimals = ui.Decimals, Indeterminate = ui.Indeterminate,
		})
		local setValue = handle.SetValue
		handle.SetValue = function(value, animate) setValue(value, animate ~= false) end
		return handle
	end,
})

-- Label (read-only): Text (string or function), Color, TextSize, TextWrapped, Align ("Left" | "Center" | "Right").
-- Wrapped labels without a Height grow with their text.
Controls.Register("Label", {
	Layout = "Inline",
	FlexWidth = true,
	TextSource = true,
	Build = function(c)
		local ui, theme = c.UI, c.Theme
		local wrapped = ui.TextWrapped == true
		local auto = wrapped and ui.Height == nil
		local width = c.W("Label", 130)
		local alignment = Enum.TextXAlignment.Left
		if ui.Align == "Right" then alignment = Enum.TextXAlignment.Right elseif ui.Align == "Center" then alignment = Enum.TextXAlignment.Center end
		local baseColor = ui.Color or theme.Text
		local label = Components.Label({
			Parent = c.Parent, Name = ui.Name or "FeatureLabel", Text = tostring(c.Peek(c.Text(c.Info.Name))), TextSize = ui.TextSize or 10,
			TextColor3 = baseColor, Size = UDim2.new(0, width, 0, auto and 0 or (ui.Height or 28)), TextWrapped = wrapped,
			Font = ui.Bold == true and Components.Font.Bold or Components.Font.Regular,
			TextXAlignment = alignment, AutomaticSize = auto and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
		})
		if auto then
			label:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
				local needed = math.max(18, label.AbsoluteSize.Y)
				if c.Handle and math.abs(needed - c.Handle.Height) >= 1 then c.Resize(needed, true) end
			end)
		end
		return {
			Root = label, Width = width, Height = auto and 28 or (ui.Height or 28),
			GetValue = function() return label.Text end,
			SetValue = function(value, _animate, extra)
				label.Text = tostring(value or "")
				if typeof(extra) == "Color3" then label.TextColor3 = extra end
			end,
			SetEnabled = function(flag) label.TextColor3 = flag ~= false and baseColor or theme.Faint end,
		}
	end,
})

-- Box / Info (read-only card): Title, Text (or Description), Tone (Info | Success | Warning | Danger), Color.
Controls.Register("Box", {
	Aliases = { "Info" },
	Layout = "Stack",
	FlexWidth = true,
	TextSource = true,
	Build = function(c)
		local ui, info = c.UI, c.Info
		local handle = Widgets.InfoBox(c.Parent, {
			Name = ui.Name or "FeatureInfo", Title = ui.Title or info.Name, Text = tostring(c.Peek(c.Text(ui.Description or info.Description or ""))),
			Tone = ui.Tone, Color = ui.Color, Width = ui.Width or 170, Height = ui.Height, TextSize = ui.TextSize,
		}, c.Resize)
		return handle
	end,
})

-- Status (read-only badge): Text, Tone (Success | Warning | Danger | Info | Muted). Source may return text, tone.
Controls.Register("Status", {
	Layout = "Inline",
	TextSource = true,
	Build = function(c)
		local ui, info = c.UI, c.Info
		local handle = Widgets.Badge(c.Parent, {
			Name = ui.Name, Text = tostring(c.Peek(c.Text(info.Status or "READY"))), Tone = ui.Tone or "Success",
			Size = UDim2.new(0, ui.Width or c.Metrics.StatusWidth, 0, c.H(30)),
		})
		return handle
	end,
})

-- Stat (read-only): Label, Value; update with StatePath / Source / OnReady.
Controls.Register("Stat", {
	Layout = "Inline",
	Build = function(c)
		local ui, info = c.UI, c.Info
		local handle = Widgets.Stat(c.Parent, {
			Name = ui.Name, Label = ui.Label or info.Name, Value = tostring(c.Peek(ui.Value or "0")), ValueColor = ui.Color,
			Width = c.W("Progress", 92), Height = ui.Height or 46, TextSize = ui.TextSize,
		})
		return handle
	end,
})

-- Console (read-only log): Lines, MaxLines, Timestamps, Height. Use OnReady(handle) then handle.Append(text, level).
Controls.Register("Console", {
	Aliases = { "Log" },
	Layout = "Stack",
	FlexWidth = true,
	Build = function(c)
		local ui = c.UI
		local handle = Widgets.Console(c.Parent, {
			Name = ui.Name, Width = ui.Width or 240, Height = ui.Height or 120, MaxLines = ui.MaxLines, Timestamps = ui.Timestamps,
			TextSize = ui.TextSize, Lines = c.Peek(ui.Lines),
		}, c.Scope)
		return handle
	end,
})

-- Custom: UI.Build(holder, context) fills a holder frame with anything; it may return { GetValue, SetValue, SetEnabled }.
Controls.Register("Custom", {
	Layout = "Auto",
	FlexWidth = true,
	Build = function(c)
		local ui = c.UI
		if type(ui.Build) ~= "function" then error("Custom control needs UI.Build(holder, context)", 0) end
		local holder = newFrame(c, ui.Name or "Custom", ui.Width or 150, ui.Height or 30)
		local result = ui.Build(holder, c)
		local handle = { Root = holder }
		if typeof(result) == "Instance" then
			result.Parent = holder
		elseif type(result) == "table" then
			for _, key in ipairs({ "GetValue", "SetValue", "SetEnabled" }) do handle[key] = result[key] end
		end
		return handle
	end,
})

-- Group: several controls in one feature row. UI.Controls = { { Caption = "Color", Control = "ColorPicker", ... }, ... }.
-- Each item is a normal UI table (own StatePath / OnChanged); Key names it in GetValue().
-- Group: stacks sub-controls. With Collapsible = true it becomes a foldout section: a header row (Title) that expands and
-- collapses its items. Options: Title, Key (session fold state under runtime.ui.fold.<Key>), Collapsed (default true).
-- Collapsible groups nest (ESP uses this) and report their height changes up through OnHeightChanged.
Controls.Register("Group", {
	Aliases = { "Panel", "Foldout" },
	Layout = "Stack",
	FlexWidth = true,
	ManualSync = true,
	Build = function(c)
		local ui, theme = c.UI, c.Theme
		local items = type(ui.Controls) == "table" and ui.Controls or {}
		local gap = ui.Gap or 8
		local collapsible = ui.Collapsible == true
		local HEADER = 30
		local foldPath = collapsible and c.State and ("runtime.ui.fold." .. tostring(ui.Key or ui.Title or ui.Name or "group"):gsub("[^%w_]", "_")) or nil
		local expanded = false
		if collapsible then
			local remembered = foldPath and c.State:Get(foldPath)
			if type(remembered) == "boolean" then expanded = remembered else expanded = ui.Collapsed == false end
		end
		local root = newFrame(c, ui.Name or "Group", ui.Width or 240, 10)
		local entries = {}
		local relayout
		local header, chevron
		if collapsible then
			header = Components.New("TextButton", {
				Name = "FoldHeader", Text = "", AutoButtonColor = false, BackgroundColor3 = theme.Surface3, BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, HEADER), Parent = root,
			}, { Components.Corner(6), Components.Stroke(theme.Border, 0.75, 1) })
			Components.Label({ Parent = header, Name = "Title", Text = tostring(ui.Title or ui.Name or "Section"), Size = UDim2.new(1, -40, 1, 0), Position = UDim2.fromOffset(10, 0), TextSize = 10, Font = Components.Font.Bold, TextColor3 = theme.Text, TextTruncate = Enum.TextTruncate.AtEnd })
			chevron = Components.Label({ Parent = header, Name = "Chevron", Text = ">", Size = UDim2.fromOffset(18, 18), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), TextSize = 12, Font = Components.Font.Bold, TextColor3 = theme.Muted, TextXAlignment = Enum.TextXAlignment.Center })
		end
		for index, sub in ipairs(items) do
			if type(sub) == "table" and c.Depth < 3 then
				local frame = Components.New("Frame", { Name = "Item_" .. tostring(index), BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), Visible = not collapsible or expanded, Parent = root })
				local handle = Controls.Render({
					Info = c.Info, UI = sub, Parent = frame, Scope = c.Scope, Jkrouzt = c.Jkrouzt, Registry = c.Registry,
					Available = true, Metrics = c.Metrics, Depth = c.Depth + 1,
				})
				local caption
				local captionText = sub.Caption or sub.Title
				if captionText and sub.Collapsible ~= true then
					caption = Components.Label({ Parent = frame, Text = tostring(captionText), TextSize = 10, Font = Components.Font.Medium, TextColor3 = theme.Muted, TextTruncate = Enum.TextTruncate.AtEnd })
				end
				handle.OnHeightChanged = function() if relayout then relayout() end end
				entries[#entries + 1] = { Frame = frame, Handle = handle, Caption = caption, Key = tostring(sub.Key or index) }
			end
		end
		relayout = function()
			local y = 0
			local indent = collapsible and 6 or 0
			if collapsible then
				chevron.Rotation = expanded and 90 or 0
				y = HEADER + (expanded and gap or 0)
			end
			for _, entry in ipairs(entries) do
				local handle, frame = entry.Handle, entry.Frame
				frame.Visible = not collapsible or expanded
				if frame.Visible then
					local itemRoot = handle.Root
					local height
					if handle.Layout == "Stack" then
						local captionHeight = entry.Caption and 16 or 0
						height = captionHeight + handle.Height
						if entry.Caption then
							entry.Caption.Position = UDim2.new(0, 0, 0, 0)
							entry.Caption.Size = UDim2.new(1, 0, 0, 14)
						end
						itemRoot.AnchorPoint = Vector2.new(0, 0)
						itemRoot.Position = UDim2.new(0, 0, 0, captionHeight)
						if handle.FlexWidth then itemRoot.Size = UDim2.new(1, 0, 0, handle.Height) end
					else
						height = math.max(handle.Height, 26)
						if entry.Caption then
							entry.Caption.Position = UDim2.new(0, 0, 0, 0)
							entry.Caption.Size = UDim2.new(1, -(handle.Width + 8), 1, 0)
						end
						itemRoot.AnchorPoint = Vector2.new(1, 0.5)
						itemRoot.Position = UDim2.new(1, 0, 0.5, 0)
					end
					frame.Position = UDim2.new(0, indent, 0, y)
					frame.Size = UDim2.new(1, -indent, 0, height)
					y += height + gap
				end
			end
			local total
			if collapsible and not expanded then total = HEADER else total = math.max(10, y - gap) end
			if c.Handle then c.Resize(total) end
			return total
		end
		if collapsible then
			c.Connect(header.Activated, function()
				expanded = not expanded
				if foldPath then c.State:Set(foldPath, expanded) end
				relayout()
			end)
		end
		local total = relayout()
		return {
			Root = root, Height = total, Items = entries,
			IsExpanded = function() return expanded end,
			SetExpanded = function(flag)
				if collapsible and (flag == true) ~= expanded then
					expanded = flag == true
					if foldPath then c.State:Set(foldPath, expanded) end
					relayout()
				end
			end,
			GetValue = function()
				local values = {}
				for _, entry in ipairs(entries) do values[entry.Key] = entry.Handle.GetValue() end
				return values
			end,
			SetValue = function(values, animate)
				if type(values) ~= "table" then return end
				for _, entry in ipairs(entries) do
					if values[entry.Key] ~= nil then entry.Handle.SetValue(values[entry.Key], animate) end
				end
			end,
			SetEnabled = function(flag)
				for _, entry in ipairs(entries) do entry.Handle.SetEnabled(flag) end
			end,
		}
	end,
})

return Controls
