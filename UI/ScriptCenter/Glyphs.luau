-- UI/ScriptCenter/Glyphs: small icons drawn from Frames (no fonts, no files, no executor assets).
-- Glyphs.Make(kind, parent, size, color, props) -> Frame. props: Position, AnchorPoint, ZIndex, Order, Bg (notch color)
local ctx = ...
local Components = ctx.Require("UI/Components")
local create = Components.New

local Glyphs = {}

local function box(root, x, y, w, h, color, radius, transparency, rotation)
	local frame = create("Frame", {
		BackgroundColor3 = color,
		BackgroundTransparency = transparency or 0,
		BorderSizePixel = 0,
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(w, h),
		Rotation = rotation or 0,
		Active = false,
		ZIndex = root.ZIndex,
		Parent = root,
	})
	if radius then
		create("UICorner", { CornerRadius = UDim.new(radius, 0), Parent = frame })
	end
	return frame
end

local function outline(root, x, y, w, h, color, radius, thickness)
	local frame = box(root, x, y, w, h, color, radius, 1)
	create("UIStroke", { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = frame })
	return frame
end

local function text(root, value, color, size)
	return Components.Label({
		Parent = root,
		Text = value,
		Size = UDim2.fromScale(1, 1),
		TextColor3 = color,
		Font = Components.Font.Bold,
		TextSize = size,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = root.ZIndex,
	})
end

local BUILD = {}

function BUILD.folder(root, color)
	box(root, 0.08, 0.16, 0.38, 0.22, color, 0.3, 0.1)
	box(root, 0.06, 0.28, 0.88, 0.58, color, 0.16)
	box(root, 0.06, 0.28, 0.88, 0.14, Color3.new(1, 1, 1), 0.3, 0.78)
end

function BUILD.doc(root, color, size)
	local t = math.max(1.5, size * 0.09)
	outline(root, 0.24, 0.1, 0.52, 0.8, color, 0.14, t)
	box(root, 0.36, 0.36, 0.28, 0.07, color, 0.5)
	box(root, 0.36, 0.52, 0.28, 0.07, color, 0.5)
	box(root, 0.36, 0.68, 0.18, 0.07, color, 0.5)
end

function BUILD.grid(root, color)
	box(root, 0.12, 0.12, 0.34, 0.34, color, 0.22)
	box(root, 0.54, 0.12, 0.34, 0.34, color, 0.22)
	box(root, 0.12, 0.54, 0.34, 0.34, color, 0.22)
	box(root, 0.54, 0.54, 0.34, 0.34, color, 0.22)
end

function BUILD.list(root, color)
	for index = 0, 2 do
		local y = 0.2 + index * 0.27
		box(root, 0.1, y, 0.11, 0.11, color, 0.5)
		box(root, 0.3, y + 0.02, 0.6, 0.075, color, 0.5)
	end
end

function BUILD.layers(root, color)
	box(root, 0.2, 0.18, 0.6, 0.17, color, 0.45, 0.35)
	box(root, 0.1, 0.42, 0.8, 0.17, color, 0.45, 0.15)
	box(root, 0.2, 0.66, 0.6, 0.17, color, 0.45, 0.35)
end

function BUILD.monitor(root, color, size)
	local t = math.max(1.5, size * 0.09)
	outline(root, 0.1, 0.14, 0.8, 0.54, color, 0.1, t)
	box(root, 0.43, 0.68, 0.14, 0.14, color, 0)
	box(root, 0.28, 0.82, 0.44, 0.07, color, 0.5)
end

function BUILD.code(root, color, size)
	text(root, "</>", color, math.max(9, math.floor(size * 0.5)))
end

function BUILD.play(root, color, size)
	text(root, "▶", color, math.max(9, math.floor(size * 0.6)))
end

function BUILD.bookmark(root, color, size, props)
	local t = math.max(1.5, size * 0.09)
	outline(root, 0.26, 0.1, 0.48, 0.8, color, 0.1, t)
	box(root, 0.37, 0.72, 0.26, 0.26, props.Bg or Color3.fromRGB(15, 20, 46), 0, 0, 45)
end

function BUILD.filter(root, color, size)
	box(root, 0.1, 0.3, 0.8, 0.06, color, 0.5)
	box(root, 0.1, 0.64, 0.8, 0.06, color, 0.5)
	box(root, 0.56, 0.2, 0.2, 0.2, color, 0.5)
	box(root, 0.24, 0.54, 0.2, 0.2, color, 0.5)
end

function BUILD.dots(root, color)
	box(root, 0.1, 0.4, 0.2, 0.2, color, 0.5)
	box(root, 0.4, 0.4, 0.2, 0.2, color, 0.5)
	box(root, 0.7, 0.4, 0.2, 0.2, color, 0.5)
end

function BUILD.sparkle(root, color)
	box(root, 0.46, 0.08, 0.08, 0.84, color, 0.5)
	box(root, 0.08, 0.46, 0.84, 0.08, color, 0.5)
	box(root, 0.46, 0.16, 0.08, 0.68, color, 0.5, 0.45, 45)
	box(root, 0.16, 0.46, 0.68, 0.08, color, 0.5, 0.45, 45)
end

function BUILD.search(root, color, size)
	local t = math.max(1.8, size * 0.11)
	outline(root, 0.1, 0.1, 0.56, 0.56, color, 0.5, t)
	box(root, 0.55, 0.7, 0.36, 0.11, color, 0.5, 0, 45)
end

function BUILD.stack(root, color)
	box(root, 0.18, 0.14, 0.64, 0.16, color, 0.45, 0.1)
	box(root, 0.12, 0.4, 0.76, 0.16, color, 0.45, 0.3)
	box(root, 0.18, 0.66, 0.64, 0.16, color, 0.45, 0.5)
end

function BUILD.cube(root, color, size)
	local t = math.max(1.5, size * 0.09)
	outline(root, 0.2, 0.2, 0.6, 0.6, color, 0.14, t).Rotation = 45
	box(root, 0.38, 0.38, 0.24, 0.24, color, 0.14, 0.2, 45)
end

function Glyphs.Make(kind, parent, size, color, props)
	props = props or {}
	local builder = BUILD[kind]
	local root = create("Frame", {
		Name = "Glyph_" .. tostring(kind),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(size, size),
		Position = props.Position or UDim2.new(),
		AnchorPoint = props.AnchorPoint or Vector2.new(0, 0),
		LayoutOrder = props.Order or 0,
		ZIndex = props.ZIndex or 1,
		Active = false,
		Parent = parent,
	})
	if builder then
		builder(root, color, size, props)
	end
	return root
end

function Glyphs.Has(kind)
	return BUILD[kind] ~= nil
end

return Glyphs
