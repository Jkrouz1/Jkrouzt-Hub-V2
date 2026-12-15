-- UI/ScriptCenter/Theme: the Script Center's look, bound to the active hub theme.
-- The Script Center no longer owns a palette. Theme.Bind(T) copies the hub's own tokens (Surface, Border, Accent, ...) into
-- Theme.Color / Theme.Accent in place, so every module that captured those tables follows Default, Modern, Mobile and any
-- custom theme. Shapes, sizes and surfaces match the rest of the hub: flat cards, one accent, small type, no gradients.
local ctx = ...
local Components = ctx.Require("UI/Components")
local create = Components.New

local Theme = {}
local FALLBACK = Components.DefaultTheme

Theme.Font = Components.Font
Theme.Color = {}
Theme.Accent = {}

local function pick(T, key)
	local value = T and T[key]
	if typeof(value) == "Color3" then
		return value
	end
	return FALLBACK[key]
end

function Theme.Bind(T)
	T = T or Components.Theme or FALLBACK
	local C, A = Theme.Color, Theme.Accent
	C.Bg = pick(T, "Surface")
	C.Panel = pick(T, "Surface2")
	C.Panel2 = pick(T, "Surface3")
	C.Panel3 = pick(T, "Surface4")
	C.Line = pick(T, "Border")
	C.Text = pick(T, "Text")
	C.Muted = pick(T, "Muted")
	C.Faint = pick(T, "Faint")
	C.Success = pick(T, "Success")
	C.Warning = pick(T, "Warning")
	C.Danger = pick(T, "Danger")
	C.White = pick(T, "White")
	A.Main = pick(T, "Accent")
	A.Strong = pick(T, "AccentStrong")
	A.Soft = pick(T, "AccentSoft")
	A.Wash = pick(T, "AccentWash")
	A.Light = A.Main:Lerp(C.White, 0.25)
end
Theme.Bind(FALLBACK)

function Theme.Hex(color)
	return string.format("#%02X%02X%02X", math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5), math.floor(color.B * 255 + 0.5))
end

-- Layout class from the width of the page: "compact" (phones), "medium", "wide".
function Theme.Size(width)
	if width < 460 then
		return "compact"
	elseif width < 760 then
		return "medium"
	end
	return "wide"
end

local function escapeRich(text)
	text = tostring(text == nil and "" or text)
	text = text:gsub("&", "&amp;")
	text = text:gsub("<", "&lt;")
	text = text:gsub(">", "&gt;")
	return text
end
Theme.EscapeRich = escapeRich

-- First letter or digit of a title, for the flat thumbnail placeholder.
function Theme.Initial(text)
	local letter = tostring(text == nil and "" or text):match("%w")
	return letter and letter:upper() or "#"
end

-- Flat hub card: Surface2 with a soft border (and the hub's depth gradient, when the theme enables it).
-- o: Name, Size, Position, Order, Radius, Color, Selected, AutoY, Clips, ZIndex, Anchor
function Theme.Card(parent, o)
	o = o or {}
	local card = Components.Card(parent, {
		Name = o.Name or "Card",
		Size = o.Size or UDim2.new(1, 0, 0, 60),
		BackgroundColor3 = o.Color or Theme.Color.Panel,
		Radius = o.Radius or 10,
		StrokeColor = o.Selected and Theme.Accent.Main or Theme.Color.Line,
		StrokeTransparency = o.Selected and 0.25 or 0.68,
	})
	card.Position = o.Position or UDim2.new()
	card.LayoutOrder = o.Order or 0
	card.ClipsDescendants = o.Clips == true
	if o.ZIndex then
		card.ZIndex = o.ZIndex
	end
	if o.Anchor then
		card.AnchorPoint = o.Anchor
	end
	if o.AutoY then
		card.AutomaticSize = Enum.AutomaticSize.Y
	end
	return card
end

-- Text label. o: Size, Position, Color, Font, TextSize, Wrap, Align ("Left"|"Center"|"Right"), Rich, Order, AutoY, Truncate, ZIndex, Name
function Theme.Label(parent, text, o)
	o = o or {}
	local label = Components.Label({
		Name = o.Name or "Label",
		Parent = parent,
		Text = tostring(text == nil and "" or text),
		Size = o.Size or UDim2.new(1, 0, 0, (o.TextSize or 10) + 6),
		Position = o.Position or UDim2.new(),
		TextColor3 = o.Color or Theme.Color.Text,
		Font = o.Font or Theme.Font.Regular,
		TextSize = o.TextSize or 10,
		TextWrapped = o.Wrap == true,
		RichText = o.Rich == true,
		LayoutOrder = o.Order or 0,
		ZIndex = o.ZIndex or 1,
		TextXAlignment = Enum.TextXAlignment[o.Align or "Left"],
		TextTruncate = o.Truncate and Enum.TextTruncate.AtEnd or Enum.TextTruncate.None,
	})
	if o.Wrap == true then
		label.TextYAlignment = Enum.TextYAlignment.Top
	end
	if o.AutoY then
		label.Size = UDim2.new(1, 0, 0, 0)
		label.AutomaticSize = Enum.AutomaticSize.Y
		label.TextWrapped = true
		label.TextYAlignment = Enum.TextYAlignment.Top
	end
	return label
end

-- Section label in the hub's own form: a short accent bar and an upper-case caption. o: Description, Order, Name
function Theme.Section(parent, title, o)
	o = o or {}
	local root = create("Frame", {
		Name = o.Name or "Section",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, o.Description and 32 or 18),
		LayoutOrder = o.Order or 0,
		Parent = parent,
	})
	create("Frame", {
		BackgroundColor3 = Theme.Accent.Main,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 3),
		Size = UDim2.fromOffset(3, 12),
		Parent = root,
	}, { Components.Corner(99) })
	Theme.Label(root, string.upper(tostring(title)), { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -10, 0, 16), Font = Theme.Font.Bold, TextSize = 9, Color = Theme.Color.Faint, Truncate = true })
	if o.Description then
		Theme.Label(root, o.Description, { Position = UDim2.fromOffset(10, 15), Size = UDim2.new(1, -10, 0, 16), Color = Theme.Color.Muted, TextSize = 9, Truncate = true })
	end
	return root
end

-- Button. o.Style: "primary" | "ghost" | "quiet" | "danger". o: Size, Position, TextSize, Order, Name, Enabled, Radius, ZIndex
function Theme.Button(parent, text, o, onClick)
	o = o or {}
	local C, A = Theme.Color, Theme.Accent
	local style = o.Style or "ghost"
	local props = {
		Name = o.Name or "Button",
		Parent = parent,
		Text = text,
		Size = o.Size or UDim2.fromOffset(96, 26),
		Position = o.Position or UDim2.new(),
		LayoutOrder = o.Order or 0,
		Font = Theme.Font.Medium,
		TextSize = o.TextSize or 10,
		CornerRadius = o.Radius or 7,
		ZIndex = o.ZIndex or 1,
		Enabled = o.Enabled,
	}
	if style == "primary" then
		props.BackgroundColor3 = A.Strong
		props.HoverColor = A.Main
		props.PressedColor = A.Soft
		props.TextColor3 = C.White
		props.StrokeColor = A.Main
		props.StrokeTransparency = 0.55
	elseif style == "quiet" then
		props.BackgroundColor3 = C.Panel
		props.HoverColor = C.Panel2
		props.PressedColor = C.Bg
		props.TextColor3 = C.Muted
		props.StrokeColor = C.Line
		props.StrokeTransparency = 0.8
	elseif style == "danger" then
		props.BackgroundColor3 = C.Panel2
		props.HoverColor = C.Panel3
		props.PressedColor = C.Panel
		props.TextColor3 = C.Danger
		props.StrokeColor = C.Danger
		props.StrokeTransparency = 0.6
	else
		props.BackgroundColor3 = C.Panel2
		props.HoverColor = C.Panel3
		props.PressedColor = C.Panel
		props.TextColor3 = C.Text
		props.StrokeColor = C.Line
		props.StrokeTransparency = 0.68
	end
	return Components.Button(props, onClick)
end

-- Small status chip. Flows inside a wrapping UIListLayout.
function Theme.Pill(parent, text, color, o)
	o = o or {}
	local height = o.Height or 18
	local pill = create("Frame", {
		Name = "Pill",
		BackgroundColor3 = color,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, height),
		LayoutOrder = o.Order or 0,
		ZIndex = o.ZIndex or 1,
		Parent = parent,
	})
	Components.Corner(99).Parent = pill
	Components.Stroke(color, 0.6, 1).Parent = pill
	create("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), Parent = pill })
	Components.Label({
		Parent = pill,
		Text = tostring(text),
		Font = Theme.Font.Bold,
		TextSize = o.TextSize or 9,
		TextColor3 = o.TextColor or color,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, height),
		ZIndex = (o.ZIndex or 1) + 1,
	})
	return pill
end

function Theme.PillRow(parent, order)
	local row = create("Frame", {
		Name = "PillRow",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order or 0,
		Parent = parent,
	})
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Wraps = true,
		Padding = UDim.new(0, 5),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = row,
	})
	return row
end

function Theme.Divider(parent, order)
	return create("Frame", {
		Name = "Divider",
		BackgroundColor3 = Theme.Color.Line,
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1),
		LayoutOrder = order or 0,
		Parent = parent,
	})
end

-- Single-line input. o: Name, Size, Position, Order, Text, Placeholder, TextSize, ZIndex. Returns the TextBox.
function Theme.Input(parent, o)
	o = o or {}
	local C, A = Theme.Color, Theme.Accent
	local box = create("TextBox", {
		Name = o.Name or "Input",
		BackgroundColor3 = C.Bg,
		BorderSizePixel = 0,
		Size = o.Size or UDim2.new(1, 0, 0, 28),
		Position = o.Position or UDim2.new(),
		LayoutOrder = o.Order or 0,
		Text = o.Text or "",
		PlaceholderText = o.Placeholder or "",
		PlaceholderColor3 = C.Faint,
		TextColor3 = C.Text,
		Font = Theme.Font.Regular,
		TextSize = o.TextSize or 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ClearTextOnFocus = false,
		ZIndex = o.ZIndex or 1,
		Parent = parent,
	})
	Components.Corner(7).Parent = box
	local stroke = Components.Stroke(C.Line, 0.55, 1)
	stroke.Parent = box
	create("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), Parent = box })
	box.Focused:Connect(function()
		stroke.Color = A.Main
		stroke.Transparency = 0.2
	end)
	box.FocusLost:Connect(function()
		stroke.Color = C.Line
		stroke.Transparency = 0.55
	end)
	return box
end

-- Segmented control. o: Items = { {Id, Label, Glyph?} }, Value, OnChange(id), ItemWidth, Height, IconOnly, Order, Position, Name
-- IconOnly draws item.Glyph (through o.Glyphs.Make) instead of the label, for narrow headers.
function Theme.Seg(parent, o)
	local C, A = Theme.Color, Theme.Accent
	local items = o.Items or {}
	local height = o.Height or 24
	local itemWidth = o.ItemWidth or 62
	local seg = create("Frame", {
		Name = o.Name or "Segmented",
		BackgroundColor3 = C.Panel,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(#items * itemWidth + 4, height),
		Position = o.Position or UDim2.new(),
		LayoutOrder = o.Order or 0,
		Parent = parent,
	})
	Components.Corner(7).Parent = seg
	Components.Stroke(C.Line, 0.68, 1).Parent = seg
	create("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 2), PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2), Parent = seg })
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder, Parent = seg })
	for index, item in ipairs(items) do
		local active = item.Id == o.Value
		local tint = active and A.Main or C.Muted
		local useGlyph = o.IconOnly and item.Glyph and o.Glyphs
		local tab = create("TextButton", {
			Name = "Segment_" .. tostring(item.Id),
			BackgroundColor3 = C.Panel3,
			BackgroundTransparency = active and 0 or 1,
			BorderSizePixel = 0,
			Size = UDim2.new(0, itemWidth, 1, 0),
			Text = useGlyph and "" or tostring(item.Label),
			Font = active and Theme.Font.Bold or Theme.Font.Medium,
			TextSize = 10,
			TextColor3 = tint,
			AutoButtonColor = false,
			LayoutOrder = index,
			Parent = seg,
		})
		Components.Corner(5).Parent = tab
		if active then
			Components.Stroke(A.Main, 0.65, 1).Parent = tab
		end
		if useGlyph then
			o.Glyphs.Make(item.Glyph, tab, 14, tint, { Position = UDim2.new(0.5, -7, 0.5, -7), ZIndex = 2 })
		end
		tab.Activated:Connect(function()
			if o.OnChange and not active then
				o.OnChange(item.Id)
			end
		end)
	end
	return seg
end

-- Vertical scroll region that fills its parent; the hub's own page does not need to scroll around it.
function Theme.Scroll(parent, o)
	o = o or {}
	local scroll = create("ScrollingFrame", {
		Name = o.Name or "Scroll",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = o.Size or UDim2.fromScale(1, 1),
		Position = o.Position or UDim2.new(),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Theme.Color.Faint,
		ScrollBarImageTransparency = 0.4,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		ClipsDescendants = true,
		Active = true,
		LayoutOrder = o.Order or 0,
		ZIndex = o.ZIndex or 1,
		Parent = parent,
	})
	create("UIPadding", { PaddingRight = UDim.new(0, o.PadRight or 7), Parent = scroll })
	return scroll
end

-- Runs fn(width, height) now (when known) and whenever the frame's size changes.
function Theme.OnSize(frame, fn)
	local lastW, lastH = -1, -1
	local function check()
		local width, height = math.floor(frame.AbsoluteSize.X), math.floor(frame.AbsoluteSize.Y)
		if width > 0 and (width ~= lastW or height ~= lastH) then
			lastW, lastH = width, height
			fn(width, height)
		end
	end
	frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(check)
	check()
end

function Theme.OnWidth(frame, fn)
	local last = -1
	Theme.OnSize(frame, function(width)
		if width ~= last then
			last = width
			fn(width)
		end
	end)
end

return Theme
