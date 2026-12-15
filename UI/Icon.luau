-- UI/Icon: font-free, file-free control icons (chevrons, close, check, plus, minus, search, dot) drawn from Frames.
-- Geometry lives in Core/IconShapes. Because nothing here depends on a font glyph or on an asset existing in the executor
-- workspace, these indicators look identical on every client and in every theme: the color is whatever you pass in
-- (a theme token such as theme.Muted / theme.Accent), and SetColor re-tints them without rebuilding.
-- Semantic feature/navigation icons are different: those are bundled PNGs loaded through UI/AssetResolver and tinted with
-- ImageColor3 (see UI/IconRegistry.Tint).
--
-- Icon.Create(parent, options) -> handle
--   options: Kind (see Shapes.Kinds), Size (px, default 14), Color (Color3), Thickness (px), Name, Position, AnchorPoint, ZIndex
--   handle:  Root (Frame), Valid (false for an unknown Kind: Root is an empty frame), SetColor(color), SetTransparency(t),
--            FadeTo(t, seconds), Destroy()
-- The icon never takes input (Active = false), so it can sit on top of a button without swallowing clicks.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Shapes = ctx.Require("Core/IconShapes")

local Icon = {}

Icon.Kinds = Shapes.Kinds

function Icon.Has(kind)
	return Shapes.Has(kind)
end

function Icon.Create(parent, options)
	options = options or {}
	local size = tonumber(options.Size) or 14
	local color = options.Color or Color3.new(1, 1, 1)
	local zIndex = options.ZIndex or 1
	local root = Components.New("Frame", {
		Name = options.Name or ("Icon_" .. tostring(options.Kind)),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(size, size),
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.new(0, 0),
		ZIndex = zIndex,
		Active = false,
		Parent = parent,
	})
	local handle = { Root = root, Valid = false }
	local primitives = Shapes.Layout(options.Kind, size, options.Thickness)
	if not primitives then
		function handle.SetColor() end
		function handle.SetTransparency() end
		function handle.FadeTo() end
		function handle.Destroy()
			pcall(function() root:Destroy() end)
		end
		return handle
	end
	handle.Valid = true

	local fills, strokes = {}, {} -- parts whose color/transparency we manage
	for _, primitive in ipairs(primitives) do
		local part = Components.New("Frame", {
			Name = primitive.Type,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(primitive.X, primitive.Y),
			BorderSizePixel = 0,
			Active = false,
			ZIndex = zIndex,
			Parent = root,
		}, { Components.New("UICorner", { CornerRadius = UDim.new(0.5, 0) }) })
		if primitive.Type == "bar" then
			part.Size = UDim2.fromOffset(primitive.Length, primitive.Thickness)
			part.Rotation = primitive.Rotation
			part.BackgroundColor3 = color
			fills[#fills + 1] = part
		elseif primitive.Type == "disc" then
			part.Size = UDim2.fromOffset(primitive.Diameter, primitive.Diameter)
			part.BackgroundColor3 = color
			fills[#fills + 1] = part
		else -- ring: transparent frame with a stroke that follows the circular corner
			part.Size = UDim2.fromOffset(primitive.Diameter, primitive.Diameter)
			part.BackgroundTransparency = 1
			local stroke = Components.New("UIStroke", { Color = color, Thickness = primitive.Thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = part })
			strokes[#strokes + 1] = stroke
		end
	end

	function handle.SetColor(nextColor)
		if typeof(nextColor) ~= "Color3" then
			return
		end
		for _, part in ipairs(fills) do
			part.BackgroundColor3 = nextColor
		end
		for _, stroke in ipairs(strokes) do
			stroke.Color = nextColor
		end
	end
	function handle.SetTransparency(value)
		for _, part in ipairs(fills) do
			part.BackgroundTransparency = value
		end
		for _, stroke in ipairs(strokes) do
			stroke.Transparency = value
		end
	end
	function handle.FadeTo(value, seconds)
		for _, part in ipairs(fills) do
			Components.Tween(part, seconds or 0.18, { BackgroundTransparency = value })
		end
		for _, stroke in ipairs(strokes) do
			Components.Tween(stroke, seconds or 0.18, { Transparency = value })
		end
	end
	function handle.Destroy()
		pcall(function() root:Destroy() end)
	end
	return handle
end

-- Shared widgets (Dropdown, Checkbox, stepper, IconButton) cannot require this module directly (Components is loaded first),
-- so Icon registers its factory on Components when it loads. Widgets fall back to plain ASCII if it was never loaded.
Components.CreateIcon = Icon.Create

return Icon
