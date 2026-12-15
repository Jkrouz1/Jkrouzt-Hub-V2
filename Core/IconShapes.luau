-- Core/IconShapes: font-free, file-free icon geometry for small control indicators (chevrons, close, check, plus, minus, search, dot).
-- Pure math (no Roblox APIs) so it runs under plain Lua 5.3 in the offline development suite UI/Icon.luau turns the primitives into
-- rotated Frames, so these icons never depend on a font glyph or on an asset being present in the executor workspace.
--
-- Shapes are authored on a unit square. Layout(kind, size, thickness) returns pixel primitives relative to a size x size box:
--   { Type = "bar",  X, Y (center), Length, Thickness, Rotation (degrees) }
--   { Type = "ring", X, Y (center), Diameter, Thickness }          -- outline circle
--   { Type = "disc", X, Y (center), Diameter }                      -- filled circle
local Shapes = {}

local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local SHAPES = {
	["chevron-down"] = { Segments = { { 0.24, 0.38, 0.50, 0.64 }, { 0.50, 0.64, 0.76, 0.38 } } },
	["chevron-up"] = { Segments = { { 0.24, 0.62, 0.50, 0.36 }, { 0.50, 0.36, 0.76, 0.62 } } },
	["chevron-left"] = { Segments = { { 0.62, 0.24, 0.36, 0.50 }, { 0.36, 0.50, 0.62, 0.76 } } },
	["chevron-right"] = { Segments = { { 0.38, 0.24, 0.64, 0.50 }, { 0.64, 0.50, 0.38, 0.76 } } },
	close = { Segments = { { 0.26, 0.26, 0.74, 0.74 }, { 0.74, 0.26, 0.26, 0.74 } } },
	menu = { Segments = { { 0.18, 0.28, 0.82, 0.28 }, { 0.18, 0.50, 0.82, 0.50 }, { 0.18, 0.72, 0.82, 0.72 } } },
	check = { Segments = { { 0.20, 0.52, 0.42, 0.74 }, { 0.42, 0.74, 0.80, 0.30 } } },
	plus = { Segments = { { 0.50, 0.22, 0.50, 0.78 }, { 0.22, 0.50, 0.78, 0.50 } } },
	minus = { Segments = { { 0.22, 0.50, 0.78, 0.50 } } },
	search = { Rings = { { 0.44, 0.44, 0.52 } }, Segments = { { 0.64, 0.64, 0.82, 0.82 } } },
	dot = { Discs = { { 0.50, 0.50, 0.34 } } },
}

function Shapes.Has(kind)
	return SHAPES[kind] ~= nil
end

function Shapes.Kinds()
	local out = {}
	for kind in pairs(SHAPES) do
		out[#out + 1] = kind
	end
	table.sort(out)
	return out
end

-- A stroke width that reads well at the given size: ~12% of the box, never thinner than 1.5 px.
function Shapes.DefaultThickness(size)
	return math.max(1.5, size * 0.12)
end

-- Returns an array of primitives, or nil for an unknown kind. Unknown/invalid sizes are clamped, never fatal.
function Shapes.Layout(kind, size, thickness)
	local shape = SHAPES[kind]
	if not shape then
		return nil
	end
	size = tonumber(size) or 14
	if size ~= size or size < 4 then
		size = 4
	end
	thickness = tonumber(thickness) or Shapes.DefaultThickness(size)
	if thickness ~= thickness or thickness < 1 then
		thickness = 1
	end
	local out = {}
	for _, ring in ipairs(shape.Rings or {}) do
		out[#out + 1] = { Type = "ring", X = ring[1] * size, Y = ring[2] * size, Diameter = ring[3] * size, Thickness = thickness }
	end
	for _, disc in ipairs(shape.Discs or {}) do
		out[#out + 1] = { Type = "disc", X = disc[1] * size, Y = disc[2] * size, Diameter = disc[3] * size }
	end
	for _, segment in ipairs(shape.Segments or {}) do
		local x1, y1, x2, y2 = segment[1] * size, segment[2] * size, segment[3] * size, segment[4] * size
		local dx, dy = x2 - x1, y2 - y1
		out[#out + 1] = {
			Type = "bar",
			X = (x1 + x2) / 2,
			Y = (y1 + y2) / 2,
			Length = math.sqrt(dx * dx + dy * dy) + thickness * 0.5, -- slight overshoot so joined bars close up without a notch
			Thickness = thickness,
			Rotation = math.deg(atan2(dy, dx)),
		}
	end
	return out
end

return Shapes
