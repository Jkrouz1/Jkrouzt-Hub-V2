-- UI/Widgets: higher-level controls built on UI/Components (Stepper, NumberInput, Segmented, RangeSlider,
-- ColorPicker, Console, Badge, Stat, InfoBox). Every widget returns a table with Root plus
-- GetValue / SetValue(value, animate) / SetEnabled(flag); SetValue never fires the widget's own callbacks.
-- Rule: widgets never drive state with TextTransparency (row entrance animations rewrite it); use colors.
local ctx = ...
local Components = ctx.Require("UI/Components")

local Widgets = {}
local create = Components.New
local tween = Components.Tween

local function connect(scope, signal, callback)
	if scope and signal then
		scope:Connect(signal, callback)
	elseif signal then
		signal:Connect(callback)
	end
end

local function inputService(options)
	return options.UserInputService or game:GetService("UserInputService")
end

local function toneColor(theme, tone)
	if tone == "Success" then return theme.Success end
	if tone == "Warning" then return theme.Warning end
	if tone == "Danger" or tone == "Error" then return theme.Danger end
	if tone == "Muted" then return theme.Faint end
	return theme.Accent
end

local function shakeX(guiObject, baseX, baseY)
	task.spawn(function()
		for _, dx in ipairs({ 4, -4, 3, -3, 0 }) do
			if not guiObject.Parent then return end
			guiObject.Position = UDim2.new(0, baseX + dx, 0, baseY)
			task.wait(0.03)
		end
	end)
end

-- Color helpers (also used by UI/Controls). Values may be "#RRGGBB", "#RGB", Color3 or { R, G, B }.
function Widgets.HexToColor(value)
	if typeof(value) == "Color3" then return value end
	if type(value) == "table" then
		local r = tonumber(value.R or value.r or value[1])
		local g = tonumber(value.G or value.g or value[2])
		local b = tonumber(value.B or value.b or value[3])
		if r and g and b then
			if r <= 1 and g <= 1 and b <= 1 then return Color3.new(r, g, b) end
			return Color3.fromRGB(math.clamp(r, 0, 255), math.clamp(g, 0, 255), math.clamp(b, 0, 255))
		end
		return nil
	end
	if type(value) ~= "string" then return nil end
	local hex = string.match(value, "^%s*#?(%x%x%x%x%x%x)%s*$")
	if not hex then
		local short = string.match(value, "^%s*#?(%x%x%x)%s*$")
		if short then hex = string.gsub(short, "(%x)", "%1%1") end
	end
	if not hex then return nil end
	return Color3.fromRGB(tonumber(string.sub(hex, 1, 2), 16), tonumber(string.sub(hex, 3, 4), 16), tonumber(string.sub(hex, 5, 6), 16))
end

function Widgets.ColorToHex(color)
	return string.format("#%02X%02X%02X", math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5), math.floor(color.B * 255 + 0.5))
end

-- Badge: live status pill. SetValue(text, animate, tone).
function Widgets.Badge(parent, options)
	options = options or {}
	local theme = Components.Theme
	local color = toneColor(theme, options.Tone)
	local text = tostring(options.Text or "READY")
	local root = create("Frame", {
		Name = options.Name or "Status",
		BackgroundColor3 = color,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		Size = options.Size or UDim2.new(0, 84, 0, 24),
		Parent = parent,
	}, { Components.Corner(Components.Radius.Pill), Components.Stroke(color, 0.60, 1) })
	local border = root:FindFirstChildOfClass("UIStroke")
	local dot = create("Frame", {
		Size = UDim2.new(0, 6, 0, 6),
		Position = UDim2.new(0, 9, 0.5, -3),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = root,
	}, { Components.Corner(Components.Radius.Pill) })
	local label = Components.Label({
		Parent = root,
		Text = string.upper(text),
		Font = Components.Font.Bold,
		TextSize = 8,
		TextColor3 = color,
		Size = UDim2.new(1, -25, 1, 0),
		Position = UDim2.new(0, 21, 0, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local function setTone(tone)
		local nextColor = toneColor(theme, tone)
		tween(root, 0.14, { BackgroundColor3 = nextColor })
		tween(dot, 0.14, { BackgroundColor3 = nextColor })
		tween(label, 0.14, { TextColor3 = nextColor })
		if border then tween(border, 0.14, { Color = nextColor }) end
	end
	return {
		Root = root,
		GetValue = function() return text end,
		SetValue = function(nextText, _animate, tone)
			text = tostring(nextText or "")
			label.Text = string.upper(text)
			if tone ~= nil then setTone(tone) end
		end,
		SetTone = setTone,
		SetEnabled = function() end,
	}
end

-- Stat: compact caption + value card. SetValue(text).
function Widgets.Stat(parent, options)
	options = options or {}
	local theme = Components.Theme
	local root = Components.Card(parent, {
		Name = options.Name or "Stat",
		Size = options.Size or UDim2.new(0, options.Width or 92, 0, options.Height or 46),
		BackgroundColor3 = options.BackgroundColor3 or theme.Surface,
	})
	local caption = Components.Label({
		Parent = root, Text = string.upper(tostring(options.Label or "VALUE")), Font = Components.Font.Bold,
		TextSize = 8, TextColor3 = theme.Faint, Size = UDim2.new(1, -16, 0, 14), Position = UDim2.new(0, 8, 0, 6),
	})
	local value = Components.Label({
		Parent = root, Text = tostring(options.Value or "0"), Font = Components.Font.Bold, TextSize = options.TextSize or 14,
		TextColor3 = options.ValueColor or theme.Text, Size = UDim2.new(1, -16, 0, 22), Position = UDim2.new(0, 8, 0, 20),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	return {
		Root = root,
		GetValue = function() return value.Text end,
		SetValue = function(nextValue) value.Text = tostring(nextValue or "") end,
		SetLabel = function(text) caption.Text = string.upper(tostring(text or "")) end,
		SetColor = function(color) value.TextColor3 = color end,
		SetEnabled = function() end,
	}
end

-- InfoBox: titled text card with a tone rail. Height follows the wrapped text unless Height is given;
-- onResize(height) is called when it changes so the owning row can grow.
function Widgets.InfoBox(parent, options, onResize)
	options = options or {}
	local theme = Components.Theme
	local color = toneColor(theme, options.Tone)
	local fixedHeight = tonumber(options.Height)
	local height = fixedHeight or 56
	local root = Components.Card(parent, {
		Name = options.Name or "Info",
		Size = UDim2.new(0, options.Width or 170, 0, height),
		BackgroundColor3 = options.BackgroundColor3 or theme.Surface2,
	})
	local rail = create("Frame", {
		Name = "Rail", BackgroundColor3 = options.Color or color, BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 0, 8), Size = UDim2.new(0, 3, 1, -16), Parent = root,
	}, { Components.Corner(Components.Radius.Pill) })
	local title = Components.Label({
		Parent = root, Text = tostring(options.Title or "INFO"), Font = Components.Font.Bold, TextSize = 9,
		TextColor3 = options.Color or theme.Text, Size = UDim2.new(1, -26, 0, 16), Position = UDim2.new(0, 14, 0, 8),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local body = Components.Label({
		Parent = root, Text = tostring(options.Text or ""), Font = Components.Font.Regular, TextSize = options.TextSize or 9,
		TextColor3 = theme.Muted, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, -26, 0, 0), Position = UDim2.new(0, 14, 0, 26), AutomaticSize = Enum.AutomaticSize.Y,
	})
	if not fixedHeight then
		body:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			local needed = math.max(40, 26 + body.AbsoluteSize.Y + 10)
			if math.abs(needed - height) >= 1 then
				height = needed
				root.Size = UDim2.new(root.Size.X.Scale, root.Size.X.Offset, 0, needed)
				if onResize then pcall(onResize, needed) end
			end
		end)
	end
	return {
		Root = root,
		GetValue = function() return body.Text end,
		SetValue = function(text) body.Text = tostring(text or "") end,
		SetTitle = function(text) title.Text = tostring(text or "") end,
		GetHeight = function() return height end,
		SetColor = function(nextColor)
			if typeof(nextColor) == "Color3" then
				rail.BackgroundColor3 = nextColor
				title.TextColor3 = nextColor
			end
		end,
		SetEnabled = function() end,
	}
end

-- Stepper: [-] value [+]. Hold a button to repeat (accelerating). Options: Minimum, Maximum, Step, Decimals,
-- Suffix, Format(value) -> text, Wrap (loop past the ends), Width, Height.
function Widgets.Stepper(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local minimum = tonumber(options.Minimum) or 0
	local maximum = tonumber(options.Maximum) or 100
	if maximum <= minimum then maximum = minimum + 1 end
	local step = tonumber(options.Step) or 1
	if step <= 0 then step = 1 end
	local decimals = options.Decimals or Components.DecimalsOf(step)
	local wrap = options.Wrap == true
	local active = options.Enabled ~= false
	local height = options.Height or 30
	local width = options.Width or 112
	local value = math.clamp(tonumber(options.Value) or minimum, minimum, maximum)

	local root = create("Frame", {
		Name = options.Name or "Stepper",
		BackgroundColor3 = theme.Surface3,
		BorderSizePixel = 0,
		Size = UDim2.new(0, width, 0, height),
		Parent = parent,
	}, { Components.Corner(Components.Radius.Control), Components.Stroke(theme.Border, 0.74, 1) })
	local readout = Components.Label({
		Parent = root, Name = "Value", Text = "", Font = Components.Font.Bold, TextSize = options.TextSize or 11,
		TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, height, 0, 0), Size = UDim2.new(1, -height * 2, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local minus = Components.Button({
		Name = "Minus", Parent = root, Text = "-", TextSize = 15, Font = Components.Font.Bold, TextColor3 = theme.Text,
		Size = UDim2.new(0, height, 1, 0), BackgroundColor3 = theme.Surface4, HoverColor = theme.Border, CornerRadius = Components.Radius.Control,
	}, nil, scope)
	local plus = Components.Button({
		Name = "Plus", Parent = root, Text = "+", TextSize = 15, Font = Components.Font.Bold, TextColor3 = theme.Text,
		Position = UDim2.new(1, -height, 0, 0), Size = UDim2.new(0, height, 1, 0), BackgroundColor3 = theme.Surface4,
		HoverColor = theme.Border, CornerRadius = Components.Radius.Control,
	}, nil, scope)

	-- Drawn +/- so both signs match in weight (no font glyph); the plain-text signs remain as the fallback.
	local minusIcon, plusIcon
	if Components.CreateIcon then
		local function sign(button, kind)
			local icon = Components.CreateIcon(button, { Name = "Sign", Kind = kind, Size = 12, Color = theme.Text, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = button.ZIndex + 1 })
			if icon and icon.Valid then button.Text = ""; return icon end
			return nil
		end
		minusIcon, plusIcon = sign(minus, "minus"), sign(plus, "plus")
	end

	local function format(number)
		if options.Format then
			local ok, text = pcall(options.Format, number)
			if ok and text ~= nil then return tostring(text) end
		end
		return Components.FormatNumber(number, decimals, options.Suffix)
	end
	local function snap(number)
		local snapped = minimum + math.floor((number - minimum) / step + 0.5) * step
		return Components.Round(math.clamp(snapped, minimum, maximum), decimals)
	end
	local function paint()
		readout.Text = format(value)
		readout.TextColor3 = active and theme.Text or theme.Faint
		local minusOn, plusOn = active and (wrap or value > minimum), active and (wrap or value < maximum)
		Components.SetButtonEnabled(minus, minusOn)
		Components.SetButtonEnabled(plus, plusOn)
		if minusIcon then minusIcon.SetColor(minusOn and theme.Text or theme.Faint) end
		if plusIcon then plusIcon.SetColor(plusOn and theme.Text or theme.Faint) end
	end
	local function change(direction)
		local target = value + direction * step
		if wrap then
			if target > maximum + 1e-9 then target = minimum elseif target < minimum - 1e-9 then target = maximum end
		end
		target = snap(target)
		if target == value then return end
		value = target
		paint()
		if options.OnChanged then options.OnChanged(value) end
	end

	local holdToken = 0
	local function bindHold(button, direction)
		connect(scope, button.MouseButton1Down, function()
			if not active then return end
			holdToken += 1
			local mine = holdToken
			change(direction)
			task.spawn(function()
				task.wait(0.42)
				local delay = 0.09
				while holdToken == mine and active and root.Parent do
					change(direction)
					task.wait(delay)
					delay = math.max(0.035, delay * 0.93)
				end
			end)
		end)
		local function release() holdToken += 1 end
		connect(scope, button.MouseButton1Up, release)
		connect(scope, button.MouseLeave, release)
	end
	bindHold(minus, -1)
	bindHold(plus, 1)
	if scope and scope.OnCleanup then
		scope:OnCleanup(function() holdToken += 1 end)
	end
	paint()

	return {
		Root = root,
		GetValue = function() return value end,
		SetValue = function(nextValue)
			value = snap(tonumber(nextValue) or value)
			paint()
		end,
		SetEnabled = function(flag)
			active = flag ~= false
			holdToken += 1
			paint()
		end,
	}
end

-- NumberInput: typed number with clamp/snap and shake-on-invalid. Options: Minimum, Maximum, Step, Decimals,
-- Suffix (shown while not editing), Format(value), Width, Height.
function Widgets.NumberInput(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local minimum = tonumber(options.Minimum) or -math.huge
	local maximum = tonumber(options.Maximum) or math.huge
	local step = tonumber(options.Step)
	if step and step <= 0 then step = nil end
	local decimals = options.Decimals
	if decimals == nil and step then decimals = Components.DecimalsOf(step) end
	local suffix = options.Suffix or ""
	local active = options.Enabled ~= false
	local focused = false
	local value = math.clamp(tonumber(options.Value) or (minimum > -math.huge and minimum or 0), minimum, maximum)

	local root = Components.Card(parent, {
		Name = options.Name or "NumberInput",
		Size = UDim2.new(0, options.Width or 96, 0, options.Height or 30),
		BackgroundColor3 = theme.Surface3,
		StrokeTransparency = 0.45,
		Radius = options.Radius or 6,
	})
	local border = root:FindFirstChildOfClass("UIStroke")
	local input = create("TextBox", {
		Name = "Input", BackgroundTransparency = 1, BorderSizePixel = 0, ClearTextOnFocus = false,
		Position = UDim2.new(0, 6, 0, 0), Size = UDim2.new(1, -12, 1, 0), Text = "",
		TextColor3 = theme.Text, Font = Components.Font.Bold, TextSize = options.TextSize or 11,
		TextXAlignment = Enum.TextXAlignment.Center, Parent = root,
	})

	local function plain(number)
		if decimals then return Components.FormatNumber(number, decimals, "") end
		if number % 1 == 0 then return tostring(number) end
		local text = string.format("%.3f", number)
		text = string.gsub(text, "(%.%d-)0+$", "%1")
		text = string.gsub(text, "%.$", "")
		return text
	end
	local function display(number)
		if options.Format then
			local ok, text = pcall(options.Format, number)
			if ok and text ~= nil then return tostring(text) end
		end
		return plain(number) .. suffix
	end
	local function normalize(number)
		if step then
			local base = minimum > -math.huge and minimum or 0
			number = base + math.floor((number - base) / step + 0.5) * step
		end
		number = math.clamp(number, minimum, maximum)
		if decimals then number = Components.Round(number, decimals) end
		return number
	end
	local function paintBorder(invalid)
		if not border then return end
		local color, alpha = theme.Border, 0.45
		if not active then alpha = 0.8
		elseif invalid then color, alpha = theme.Danger, 0.15
		elseif focused then color, alpha = theme.Accent, 0.15 end
		tween(border, 0.12, { Color = color, Transparency = alpha })
	end
	local function paint()
		input.Text = display(value)
		input.TextColor3 = active and theme.Text or theme.Faint
	end
	paint()

	connect(scope, input.Focused, function()
		focused = true
		paintBorder(false)
		input.Text = plain(value)
		input.CursorPosition = #input.Text + 1
		input.SelectionStart = 1
	end)
	connect(scope, input.FocusLost, function()
		focused = false
		local numberText = string.match(input.Text, "^%s*([%+%-]?%d*%.?%d+)")
		local parsed = tonumber(numberText)
		if parsed == nil then
			paintBorder(true)
			shakeX(input, 6, 0)
			task.delay(0.45, function() paintBorder(false) end)
			paint()
			return
		end
		local nextValue = normalize(parsed)
		local changed = nextValue ~= value
		value = nextValue
		paintBorder(false)
		paint()
		if changed and options.OnChanged then options.OnChanged(value) end
	end)

	return {
		Root = root,
		Input = input,
		GetValue = function() return value end,
		SetValue = function(nextValue)
			local parsed = tonumber(nextValue)
			if parsed == nil then return end
			value = normalize(parsed)
			if not focused then paint() end
		end,
		SetEnabled = function(flag)
			active = flag ~= false
			input.TextEditable = active
			paintBorder(false)
			paint()
		end,
	}
end

-- Segmented: a pill group with a sliding indicator, for 2-5 short options. Options are values or
-- { Label, Value } records. OnChanged(value, index).
function Widgets.Segmented(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local items = options.Options or {}
	local count = math.max(1, #items)
	local height = options.Height or 30
	local width = options.Width or (count * (options.SegmentWidth or 54))
	local active = options.Enabled ~= false

	local function labelOf(item)
		if type(item) == "table" then return tostring(item.Label ~= nil and item.Label or item.Value) end
		return tostring(item)
	end
	local function valueOf(item)
		if type(item) == "table" then
			if item.Value ~= nil then return item.Value end
			return item.Label
		end
		return item
	end
	local function indexOfValue(value)
		for index, item in ipairs(items) do
			if valueOf(item) == value then return index end
		end
		return nil
	end
	local selectedIndex = indexOfValue(options.Value)

	local root = create("Frame", {
		Name = options.Name or "Segmented",
		BackgroundColor3 = theme.Surface,
		BorderSizePixel = 0,
		Size = UDim2.new(0, width, 0, height),
		Parent = parent,
	}, { Components.Corner(Components.Radius.Control), Components.Stroke(theme.Border, 0.74, 1) })
	local indicator = create("Frame", {
		Name = "Indicator",
		BackgroundColor3 = theme.AccentStrong,
		BorderSizePixel = 0,
		Size = UDim2.new(1 / count, -4, 1, -4),
		Position = UDim2.new(0, 2, 0, 2),
		BackgroundTransparency = selectedIndex and 0 or 1,
		ZIndex = 2,
		Parent = root,
	}, { Components.Corner(math.max(2, Components.Radius.Control - 2)) })
	local buttons = {}

	local function paint(animate)
		if selectedIndex then
			local position = UDim2.new((selectedIndex - 1) / count, 2, 0, 2)
			if animate then
				tween(indicator, 0.18, { Position = position, BackgroundTransparency = active and 0 or 0.5 })
			else
				indicator.Position = position
				indicator.BackgroundTransparency = active and 0 or 0.5
			end
		else
			indicator.BackgroundTransparency = 1
		end
		for index, button in ipairs(buttons) do
			local color = theme.Muted
			if index == selectedIndex then color = theme.White end
			if not active then color = theme.Faint end
			if animate then tween(button, 0.14, { TextColor3 = color }) else button.TextColor3 = color end
		end
	end

	for index, item in ipairs(items) do
		local button = create("TextButton", {
			Name = "Segment_" .. tostring(index),
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.new(1 / count, 0, 1, 0),
			Position = UDim2.new((index - 1) / count, 0, 0, 0),
			Text = labelOf(item),
			Font = Components.Font.Medium,
			TextSize = options.TextSize or 9,
			TextColor3 = theme.Muted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 3,
			Parent = root,
		})
		buttons[index] = button
		connect(scope, button.MouseEnter, function()
			if active and index ~= selectedIndex then tween(button, 0.10, { TextColor3 = theme.Text }) end
		end)
		connect(scope, button.MouseLeave, function()
			if index ~= selectedIndex then tween(button, 0.12, { TextColor3 = active and theme.Muted or theme.Faint }) end
		end)
		connect(scope, button.Activated, function()
			if not active or index == selectedIndex then return end
			selectedIndex = index
			paint(true)
			if options.OnChanged then options.OnChanged(valueOf(item), index) end
		end)
	end
	paint(false)

	return {
		Root = root,
		GetValue = function()
			local item = selectedIndex and items[selectedIndex]
			if item == nil then return nil end
			return valueOf(item)
		end,
		SetValue = function(value, animate)
			selectedIndex = indexOfValue(value)
			paint(animate == true)
		end,
		SetEnabled = function(flag)
			active = flag ~= false
			for _, button in ipairs(buttons) do button.Active = active end
			paint(true)
		end,
	}
end

-- RangeSlider: two knobs. Value is { Min = low, Max = high } (string keys so it persists in settings).
-- Options: Minimum, Maximum, Step, MinGap, Low, High, Width, Height. OnChanged(low, high).
function Widgets.RangeSlider(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local uis = inputService(options)
	local minimum = tonumber(options.Minimum) or 0
	local maximum = tonumber(options.Maximum) or 100
	if maximum <= minimum then maximum = minimum + 1 end
	local step = tonumber(options.Step)
	if step and step <= 0 then step = nil end
	local decimals = step and Components.DecimalsOf(step) or 0
	local minGap = math.max(0, tonumber(options.MinGap) or 0)
	local active = options.Enabled ~= false
	local low = math.clamp(tonumber(options.Low) or minimum, minimum, maximum)
	local high = math.clamp(tonumber(options.High) or maximum, minimum, maximum)
	if low > high then low, high = high, low end

	local root = create("Frame", {
		Name = options.Name or "RangeSlider",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, options.Width or 150, 0, options.Height or 30),
		Parent = parent,
	})
	local track = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 5),
		BackgroundColor3 = theme.Surface, BorderSizePixel = 0, Parent = root,
	}, { Components.Corner(Components.Radius.Pill), Components.Stroke(theme.Border, 0.82, 1) })
	local fill = create("Frame", {
		BackgroundColor3 = theme.Accent, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), Parent = track,
	}, { Components.Corner(Components.Radius.Pill) })
	local function makeKnob(zIndex)
		return create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.new(0, 14, 0, 14), BackgroundColor3 = theme.White,
			BorderSizePixel = 0, ZIndex = zIndex, Parent = track,
		}, { Components.Corner(Components.Radius.Pill), Components.Stroke(theme.Accent, 0.4, 2) })
	end
	local knobLow, knobHigh = makeKnob(4), makeKnob(5)
	local input = create("TextButton", {
		Active = active, BackgroundTransparency = 1, Size = UDim2.new(1, 14, 1, 20), Position = UDim2.new(0, -7, 0, -10),
		Text = "", AutoButtonColor = false, ZIndex = 6, Parent = root,
	})

	local dragWhich, dragInput, releaseScroll = nil, nil, nil

	local function alphaOf(number) return (number - minimum) / (maximum - minimum) end
	local function snap(number)
		if step then
			number = minimum + math.floor((number - minimum) / step + 0.5) * step
			if decimals > 0 then number = Components.Round(number, decimals) end
		end
		return math.clamp(number, minimum, maximum)
	end
	local function paint(animate)
		local a, b = alphaOf(low), alphaOf(high)
		local fillPosition, fillSize = UDim2.new(a, 0, 0, 0), UDim2.new(b - a, 0, 1, 0)
		local lowPosition, highPosition = UDim2.new(a, 0, 0.5, 0), UDim2.new(b, 0, 0.5, 0)
		if animate then
			tween(fill, 0.12, { Position = fillPosition, Size = fillSize })
			tween(knobLow, 0.12, { Position = lowPosition })
			tween(knobHigh, 0.12, { Position = highPosition })
		else
			fill.Position, fill.Size = fillPosition, fillSize
			knobLow.Position, knobHigh.Position = lowPosition, highPosition
		end
		local alpha = active and 0 or 0.4
		fill.BackgroundTransparency = alpha
		knobLow.BackgroundTransparency = alpha
		knobHigh.BackgroundTransparency = alpha
	end
	local function apply(nextLow, nextHigh, animate, emit)
		nextLow, nextHigh = snap(nextLow), snap(nextHigh)
		if nextLow > nextHigh then nextLow, nextHigh = nextHigh, nextLow end
		local changed = nextLow ~= low or nextHigh ~= high
		low, high = nextLow, nextHigh
		paint(animate)
		if emit and changed and options.OnChanged then options.OnChanged(low, high) end
	end
	local function valueFromX(x)
		local alpha = math.clamp((x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
		return snap(minimum + (maximum - minimum) * alpha)
	end
	local function setFromX(x)
		local target = valueFromX(x)
		if dragWhich == "low" then
			apply(math.min(target, high - minGap), high, false, true)
		else
			apply(low, math.max(target, low + minGap), false, true)
		end
	end
	local function endDrag()
		if not dragWhich then return end
		dragWhich, dragInput = nil, nil
		if releaseScroll then releaseScroll(); releaseScroll = nil end
		if options.OnCommit then options.OnCommit(low, high) end
	end

	connect(scope, input.InputBegan, function(inputObject)
		if not active or dragWhich or not Components.IsPointerPress(inputObject) then return end
		local x = inputObject.Position.X
		local origin, size = track.AbsolutePosition.X, math.max(1, track.AbsoluteSize.X)
		local lowX, highX = origin + size * alphaOf(low), origin + size * alphaOf(high)
		local distanceLow, distanceHigh = math.abs(x - lowX), math.abs(x - highX)
		if distanceLow < distanceHigh then
			dragWhich = "low"
		elseif distanceLow > distanceHigh then
			dragWhich = "high"
		else
			dragWhich = x >= lowX and "high" or "low"
		end
		dragInput = inputObject
		releaseScroll = Components.LockScroll(root)
		setFromX(x)
	end)
	connect(scope, uis.InputChanged, function(inputObject)
		if dragWhich and Components.IsDragMove(dragInput, inputObject) then setFromX(inputObject.Position.X) end
	end)
	connect(scope, uis.InputEnded, function(inputObject)
		if dragWhich and Components.IsDragEnd(dragInput, inputObject) then endDrag() end
	end)
	if scope and scope.OnCleanup then
		scope:OnCleanup(function()
			if releaseScroll then releaseScroll(); releaseScroll = nil end
		end)
	end
	paint(false)

	return {
		Root = root,
		GetValue = function() return { Min = low, Max = high } end,
		GetRange = function() return low, high end,
		SetValue = function(value, animate)
			local nextLow, nextHigh = low, high
			if type(value) == "table" then
				nextLow = tonumber(value.Min or value.Low or value[1]) or low
				nextHigh = tonumber(value.Max or value.High or value[2]) or high
			end
			apply(nextLow, nextHigh, animate == true, false)
		end,
		SetEnabled = function(flag)
			active = flag ~= false
			input.Active = active
			if not active then endDrag() end
			paint(false)
		end,
	}
end

-- Console: read-only scrolling log. Append(text, level) with level Info | Warn | Error | Success | Debug.
-- Options: Width, Height, MaxLines (200), Timestamps, TextSize, Font, Lines (initial list).
function Widgets.Console(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local maxLines = math.max(10, tonumber(options.MaxLines) or 200)
	local root = create("Frame", {
		Name = options.Name or "Console",
		BackgroundColor3 = theme.Background,
		BorderSizePixel = 0,
		Size = UDim2.new(0, options.Width or 240, 0, options.Height or 120),
		Parent = parent,
	}, { Components.Corner(6), Components.Stroke(theme.Border, 0.7, 1) })
	local scroll = create("ScrollingFrame", {
		Name = "Lines",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 2, 0, 2),
		Size = UDim2.new(1, -4, 1, -4),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = theme.Accent,
		ScrollBarImageTransparency = 0.3,
		Parent = root,
	})
	create("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), Parent = scroll })
	create("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder, Parent = scroll })
	local levelColors = {
		Info = theme.Text, Warn = theme.Warning, Warning = theme.Warning, Error = theme.Danger,
		Success = theme.Success, Debug = theme.Faint,
	}
	local entries, labels = {}, {}
	local nextOrder = 0

	local function nearBottom()
		return scroll.CanvasPosition.Y >= scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteWindowSize.Y - 8
	end
	local function stickToBottom()
		task.delay(0.03, function()
			if scroll.Parent then
				scroll.CanvasPosition = Vector2.new(0, math.max(0, scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteWindowSize.Y))
			end
		end)
	end
	local function addLine(text, level)
		nextOrder += 1
		text = tostring(text)
		if options.Timestamps then text = os.date("%H:%M:%S  ", os.time()) .. text end
		entries[#entries + 1] = { Text = text, Level = level or "Info" }
		labels[#labels + 1] = Components.Label({
			Parent = scroll, LayoutOrder = nextOrder, Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Text = text, Font = options.Font or Enum.Font.Code,
			TextSize = options.TextSize or 9, TextColor3 = levelColors[level or "Info"] or theme.Text,
		})
		while #labels > maxLines do
			labels[1]:Destroy()
			table.remove(labels, 1)
			table.remove(entries, 1)
		end
	end
	local function clear()
		for _, label in ipairs(labels) do label:Destroy() end
		table.clear(labels)
		table.clear(entries)
	end
	local function setLines(list)
		clear()
		if type(list) ~= "table" then return end
		for _, item in ipairs(list) do
			if type(item) == "table" then addLine(item.Text or item[1] or "", item.Level or item[2]) else addLine(item) end
		end
		stickToBottom()
	end
	if type(options.Lines) == "table" then setLines(options.Lines) end

	return {
		Root = root,
		Append = function(text, level)
			local follow = nearBottom()
			addLine(text, level)
			if follow then stickToBottom() end
		end,
		Clear = clear,
		GetValue = function()
			local list = {}
			for _, entry in ipairs(entries) do list[#list + 1] = entry.Text end
			return list
		end,
		SetValue = function(list) setLines(list) end,
		SetEnabled = function() end,
	}
end

-- ColorPicker: swatch button opening a popup with a saturation/value field, hue bar, hex input and presets.
-- Value is "#RRGGBB" (persists in settings). OnChanged(color3, hex) fires live while dragging.
-- Options: Width, Height, Presets (list of hex/Color3; false hides), Enabled.
function Widgets.ColorPicker(parent, options, scope)
	options = options or {}
	local theme = Components.Theme
	local uis = inputService(options)
	local active = options.Enabled ~= false
	local color = Widgets.HexToColor(options.Value) or theme.Accent
	local hue, sat, val = Color3.toHSV(color)
	local open = false
	local popup, overlay, svField, svKnob, hueBar, hueKnob, hexBox, preview
	local dragMode, dragInput = nil, nil
	local popupTween

	local presets = options.Presets
	if presets == nil then
		presets = { "#FF4D4D", "#FF9F43", "#FECA57", "#1DD1A1", "#54A0FF", "#7F7FFF", "#FF9FF3", "#FFFFFF" }
	elseif presets == false then
		presets = {}
	end
	local popupWidth = 208
	local popupHeight = (#presets > 0) and 210 or 182

	local button = Components.Button({
		Name = options.Name or "ColorPicker",
		Size = UDim2.new(0, options.Width or 98, 0, options.Height or 30),
		Text = "",
		BackgroundColor3 = theme.Surface3,
		Parent = parent,
	}, nil, scope)
	local swatch = create("Frame", {
		Name = "Swatch", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 7, 0.5, 0), Size = UDim2.new(0, 18, 0, 18),
		BackgroundColor3 = color, BorderSizePixel = 0, Parent = button,
	}, { Components.Corner(5), Components.Stroke(theme.White, 0.75, 1) })
	local hexLabel = Components.Label({
		Parent = button, Text = Widgets.ColorToHex(color), Position = UDim2.new(0, 32, 0, 0), Size = UDim2.new(1, -36, 1, 0),
		Font = Components.Font.Medium, TextSize = 9, TextColor3 = theme.Muted,
	})

	local function cancelPopupTween()
		if popupTween then pcall(function() popupTween:Cancel() end); popupTween = nil end
	end
	local function destroyPopup()
		cancelPopupTween()
		if overlay then overlay:Destroy() end
		overlay, popup, svField, svKnob, hueBar, hueKnob, hexBox, preview = nil, nil, nil, nil, nil, nil, nil, nil
	end
	if scope and scope.OnCleanup then scope:OnCleanup(destroyPopup) end

	local function paint()
		color = Color3.fromHSV(hue, sat, val)
		local hex = Widgets.ColorToHex(color)
		swatch.BackgroundColor3 = color
		hexLabel.Text = hex
		if popup then
			svField.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
			svKnob.Position = UDim2.new(sat, 0, 1 - val, 0)
			hueKnob.Position = UDim2.new(hue, 0, 0.5, 0)
			preview.BackgroundColor3 = color
			if not hexBox:IsFocused() then hexBox.Text = hex end
		end
	end
	local function emit()
		if options.OnChanged then options.OnChanged(color, Widgets.ColorToHex(color)) end
	end
	local function adopt(newColor, shouldEmit)
		hue, sat, val = Color3.toHSV(newColor)
		paint()
		if shouldEmit then emit() end
	end

	local function setSV(position)
		local origin, size = svField.AbsolutePosition, svField.AbsoluteSize
		sat = math.clamp((position.X - origin.X) / math.max(1, size.X), 0, 1)
		val = 1 - math.clamp((position.Y - origin.Y) / math.max(1, size.Y), 0, 1)
		paint()
		emit()
	end
	local function setHue(position)
		hue = math.clamp((position.X - hueBar.AbsolutePosition.X) / math.max(1, hueBar.AbsoluteSize.X), 0, 1)
		paint()
		emit()
	end

	local function place(animate)
		if not open or not popup or not overlay or not button.Parent then return end
		local bounds = overlay.AbsoluteSize
		if bounds.X <= 0 or bounds.Y <= 0 then return end
		local bpos, bsize, opos = button.AbsolutePosition, button.AbsoluteSize, overlay.AbsolutePosition
		local x, y = bpos.X - opos.X, bpos.Y - opos.Y
		local gap = 5
		local below = bounds.Y - (y + bsize.Y) - gap - 8
		local above = y - gap - 8
		local openBelow = below >= popupHeight or below >= above
		local width = math.min(popupWidth, math.max(140, bounds.X - 16))
		local finalY = openBelow and (y + bsize.Y + gap) or (y - gap - popupHeight)
		finalY = math.clamp(finalY, 8, math.max(8, bounds.Y - popupHeight - 8))
		local finalX = math.clamp(x + bsize.X - width, 8, math.max(8, bounds.X - width - 8))
		popup.Position = UDim2.fromOffset(finalX, finalY)
		if animate then
			cancelPopupTween()
			popup.Size = UDim2.new(0, width, 0, 1)
			popupTween = game:GetService("TweenService"):Create(popup, TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Size = UDim2.new(0, width, 0, popupHeight) })
			popupTween:Play()
		else
			popup.Size = UDim2.new(0, width, 0, popupHeight)
		end
	end

	local function close()
		if not open then return end
		open = false
		dragMode, dragInput = nil, nil
		cancelPopupTween()
		if popup then
			local closing = game:GetService("TweenService"):Create(popup, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = UDim2.new(0, popup.AbsoluteSize.X, 0, 1) })
			popupTween = closing
			closing:Play()
			closing.Completed:Connect(function()
				if not open and popup then popup.Visible = false end
			end)
		end
	end

	local function buildPopup()
		if popup then return true end
		local screenGui = Components.FindScreenGui(button)
		if not screenGui then return false end
		overlay = create("Frame", {
			Name = (options.Name or "ColorPicker") .. "Overlay", BackgroundTransparency = 1, BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1), Active = false, Visible = false, ZIndex = 100, Parent = screenGui,
		})
		screenGui:GetPropertyChangedSignal("Enabled"):Connect(function()
			if not screenGui.Enabled then close() end
		end)
		popup = create("Frame", {
			Name = (options.Name or "ColorPicker") .. "Popup", Visible = false, BackgroundColor3 = theme.Surface2, BorderSizePixel = 0,
			Size = UDim2.new(0, popupWidth, 0, 1), ClipsDescendants = true, Active = true, ZIndex = 101, Parent = overlay,
		}, { Components.Corner(Components.Radius.Card), Components.Stroke(theme.Border, 0.32, 1) })

		svField = create("TextButton", {
			Name = "SaturationValue", Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.fromHSV(hue, 1, 1), BorderSizePixel = 0,
			Position = UDim2.new(0, 10, 0, 10), Size = UDim2.new(1, -20, 0, 112), ClipsDescendants = true, ZIndex = 102, Parent = popup,
		}, { Components.Corner(8) })
		local whiteLayer = create("Frame", { Name = "White", Active = false, BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 103, Parent = svField })
		create("UIGradient", { Transparency = NumberSequence.new(0, 1), Parent = whiteLayer })
		local blackLayer = create("Frame", { Name = "Black", Active = false, BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 104, Parent = svField })
		create("UIGradient", { Transparency = NumberSequence.new(1, 0), Rotation = 90, Parent = blackLayer })
		svKnob = create("Frame", {
			Name = "Knob", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(sat, 0, 1 - val, 0), Size = UDim2.new(0, 14, 0, 14),
			BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 105, Parent = svField,
		}, { Components.Corner(Components.Radius.Pill), Components.Stroke(Color3.new(1, 1, 1), 0, 2) })

		hueBar = create("TextButton", {
			Name = "Hue", Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
			Position = UDim2.new(0, 10, 0, 130), Size = UDim2.new(1, -20, 0, 14), ZIndex = 102, Parent = popup,
		}, { Components.Corner(7) })
		local stops = {}
		for index = 0, 6 do
			stops[#stops + 1] = ColorSequenceKeypoint.new(index / 6, Color3.fromHSV(index == 6 and 0 or index / 6, 1, 1))
		end
		create("UIGradient", { Color = ColorSequence.new(stops), Parent = hueBar })
		hueKnob = create("Frame", {
			Name = "Knob", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(hue, 0, 0.5, 0), Size = UDim2.new(0, 6, 0, 20),
			BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 103, Parent = hueBar,
		}, { Components.Corner(3), Components.Stroke(Color3.new(0, 0, 0), 0.5, 1) })

		preview = create("Frame", {
			Name = "Preview", Position = UDim2.new(0, 10, 0, 152), Size = UDim2.new(0, 22, 0, 22), BackgroundColor3 = color,
			BorderSizePixel = 0, ZIndex = 102, Parent = popup,
		}, { Components.Corner(6), Components.Stroke(theme.White, 0.75, 1) })
		local hexHolder = Components.Card(popup, {
			Name = "HexHolder", Size = UDim2.new(0, 92, 0, 22), BackgroundColor3 = theme.Surface3, StrokeTransparency = 0.5, Radius = 6,
		})
		hexHolder.Position = UDim2.new(0, 38, 0, 152)
		hexHolder.ZIndex = 102
		hexBox = create("TextBox", {
			Name = "Hex", BackgroundTransparency = 1, BorderSizePixel = 0, ClearTextOnFocus = false, Text = Widgets.ColorToHex(color),
			PlaceholderText = "#RRGGBB", PlaceholderColor3 = theme.Faint, TextColor3 = theme.Text, Font = Components.Font.Medium, TextSize = 10,
			Position = UDim2.new(0, 8, 0, 0), Size = UDim2.new(1, -16, 1, 0), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 103, Parent = hexHolder,
		})
		hexBox.FocusLost:Connect(function()
			local parsed = Widgets.HexToColor(hexBox.Text)
			if parsed then
				adopt(parsed, true)
			else
				hexBox.Text = Widgets.ColorToHex(color)
			end
		end)

		for index, preset in ipairs(presets) do
			local presetColor = Widgets.HexToColor(preset)
			if presetColor and index <= 8 then
				local chip = create("TextButton", {
					Name = "Preset_" .. tostring(index), Text = "", AutoButtonColor = false, BackgroundColor3 = presetColor, BorderSizePixel = 0,
					Position = UDim2.new(0, 10 + (index - 1) * 24, 0, 182), Size = UDim2.new(0, 18, 0, 18), ZIndex = 102, Parent = popup,
				}, { Components.Corner(5), Components.Stroke(theme.White, 0.8, 1) })
				chip.Activated:Connect(function() adopt(presetColor, true) end)
			end
		end

		svField.InputBegan:Connect(function(inputObject)
			if dragMode or not Components.IsPointerPress(inputObject) then return end
			dragMode, dragInput = "sv", inputObject
			setSV(inputObject.Position)
		end)
		hueBar.InputBegan:Connect(function(inputObject)
			if dragMode or not Components.IsPointerPress(inputObject) then return end
			dragMode, dragInput = "hue", inputObject
			setHue(inputObject.Position)
		end)
		return true
	end

	connect(scope, button.Activated, function()
		if not active then return end
		if open then close() return end
		if not buildPopup() then return end
		open = true
		popup.Visible = true
		overlay.Visible = true
		paint()
		place(true)
	end)
	connect(scope, uis.InputChanged, function(inputObject)
		if not dragMode or not Components.IsDragMove(dragInput, inputObject) then return end
		if dragMode == "sv" then setSV(inputObject.Position) else setHue(inputObject.Position) end
	end)
	connect(scope, uis.InputEnded, function(inputObject)
		if dragMode and Components.IsDragEnd(dragInput, inputObject) then
			dragMode, dragInput = nil, nil
			if options.OnCommit then options.OnCommit(color, Widgets.ColorToHex(color)) end
		end
	end)
	connect(scope, uis.InputBegan, function(inputObject)
		if not open or not popup then return end
		if inputObject.UserInputType == Enum.UserInputType.Keyboard then
			if inputObject.KeyCode == Enum.KeyCode.Escape and not (hexBox and hexBox:IsFocused()) then close() end
			return
		end
		if not Components.IsPointerPress(inputObject) then return end
		local point = inputObject.Position
		if not Components.Contains(popup, point) and not Components.Contains(button, point) then close() end
	end)
	connect(scope, button:GetPropertyChangedSignal("AbsolutePosition"), function() place(false) end)
	connect(scope, button:GetPropertyChangedSignal("AbsoluteSize"), function() place(false) end)
	connect(scope, button.AncestryChanged, function(_, parentNow)
		if not parentNow then
			close()
			destroyPopup()
		end
	end)
	local camera = workspace.CurrentCamera
	if camera then
		connect(scope, camera:GetPropertyChangedSignal("ViewportSize"), function() place(false) end)
	end
	paint()

	return {
		Root = button,
		GetValue = function() return Widgets.ColorToHex(color) end,
		GetColor = function() return color end,
		SetValue = function(value)
			local parsed = Widgets.HexToColor(value)
			if parsed then adopt(parsed, false) end
		end,
		SetEnabled = function(flag)
			active = flag ~= false
			if not active then close() end
			Components.SetButtonEnabled(button, active)
		end,
		Close = close,
		IsOpen = function() return open end,
	}
end

return Widgets
