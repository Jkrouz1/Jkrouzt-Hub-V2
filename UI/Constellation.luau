-- UI/Constellation: 3D drifting-points background that periodically assembles real molecules, drawn with a fixed pool of Frames.
-- Mount(parent, jk, theme, scope, options) builds the canvas and registers ONE effect with UI/EffectManager:
--   * Depth:    the sim is 3D. Dots shrink/dim with distance, links fade along their length (UIGradient) from the near end to
--               the far end, so connections visibly run *behind* other points instead of lying flat.
--   * Chemistry: every few seconds a molecule (water, caffeine, dopamine...) assembles from the points: atoms = dots (N/O get
--               a faint tint, H is small), bonds = links (double bonds are two parallel lines), the molecule tumbles in 3D and
--               its formula + name fade in underneath, then it dissolves back into the drift.
--   * Pool:     dots, links and two labels are created once (grown only if Density is raised); nothing is created or
--               destroyed while running.
--   * Cost:     ~20 updates/second, properties only; the manager skips it while the window is hidden and degrades/stops it
--               if a step becomes expensive (Degrade = fewer links, single-line bonds).
--   * Layering: non-interactive (Active = false), transparent, sits at the ZIndex you give it, so it can never cover text or
--               controls or swallow input.
--   * Modes (from Core/EffectPolicy): "off" (hidden, no loop), "static" (one calm posed molecule, no loop, reduced motion),
--     "animated".
-- Settings (all optional): Density, LinkDistance, Speed, Opacity, Molecules (false = plain drifting web),
--   Labels (false = hide formula text), ElementColors (false = no N/O tint).
-- Variant (settings.ui.effects.constellationVariant, see Core/EffectPolicy; live, no rebuild of the interface needed):
--   "Chemistry" (default) molecules assemble out of the points;
--   "Plain"     the same drifting web with the chemistry switched off;
--   "Strong"    chemistry off AND a stronger web: more points, longer reach, more links, brighter lines and dots.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local Sim = ctx.Require("Core/ConstellationSim")

local Constellation = {}
local function clamp(value, low, high) return math.min(high, math.max(low, value)) end

local DOT_SIZE = 3 -- pixels for a carbon-sized dot at normal depth
local DEPTH_DIM = 0.62 -- how much a dot on the far plane is dimmed
local LINE_ALPHA_FAR, LINE_ALPHA_NEAR = 0.03, 0.14 -- proximity link opacity at the distance limit / when points touch
local BOND_ALPHA = 0.42 -- chemical bond opacity
local LINE_DEPTH_DIM = 0.72 -- how much the far end of a link fades
local DOUBLE_BOND_GAP = 3.2 -- pixels between the two lines of a double bond
local TINT_AMOUNT = 0.4
local DEFAULT_DENSITY, DEFAULT_MAX_LINKS = 22, 22
local MAX_POINTS = 40 -- Core/ConstellationSim hard cap (also the preview pool size)
-- "Strong" variant multipliers. Everything stays bounded by the sim's own clamps (points, link distance, link slots).
local STRONG = { Count = 1.5, LinkDistance = 1.45, MaxLinks = 2.2, Line = 1.9, Dot = 1.25 }

-- A GuiObject is really on screen only if it and every ancestor up to its ScreenGui is visible.
local function onScreen(gui)
	local node = gui
	while node do
		if node:IsA("GuiObject") then
			if not node.Visible then
				return false
			end
		elseif node:IsA("LayerCollector") then
			return node.Enabled and node.Parent ~= nil
		end
		node = node.Parent
	end
	return false
end

-- options: ZIndex (default 1), Count, MaxLinks, Rate (default 20), Settings, Preview
local function mountConstellation(parent, jk, theme, scope, options)
	options = options or {}
	local fallbackTint = theme.Accent
	local TINTS = Color3 and Color3.fromRGB and { N = Color3.fromRGB(122, 168, 255), O = Color3.fromRGB(255, 128, 118) } or { N = fallbackTint, O = fallbackTint }
	local manager = EffectManager.Get(jk)
	local settings = options.Settings or {}
	local zIndex = options.ZIndex or 1

	local canvas = Components.New("Frame", {
		Name = "Constellation",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0, 0),
		ZIndex = zIndex,
		Active = false,
		Selectable = false,
		ClipsDescendants = true,
		Parent = parent,
	})

	local function aspectOf()
		local size = canvas.AbsoluteSize
		if size.Y < 1 then
			return 1.6
		end
		return size.X / size.Y
	end

	local variant = "Chemistry"
	local lineBoost, dotBoost = 1, 1
	local function readVariant()
		variant = Policy.ConstellationVariant(jk and jk.State)
		return variant
	end

	local function readSettings(source)
		source = type(source) == "table" and source or {}
		readVariant()
		local strong = variant == "Strong"
		lineBoost, dotBoost = strong and STRONG.Line or 1, strong and STRONG.Dot or 1
		local count = math.floor(tonumber(source.Density) or options.Count or DEFAULT_DENSITY)
		local maxLinks = options.MaxLinks or DEFAULT_MAX_LINKS
		local linkDistance = tonumber(source.LinkDistance) or 0.32
		if strong then
			count = math.min(MAX_POINTS, math.floor(count * STRONG.Count))
			maxLinks = math.min(200, math.floor(maxLinks * STRONG.MaxLinks))
			linkDistance = math.min(2, linkDistance * STRONG.LinkDistance)
		end
		return {
			Count = count,
			MaxLinks = maxLinks,
			LinkDistance = linkDistance,
			Speed = tonumber(source.Speed) or 0.018,
			Molecules = source.Molecules ~= false and variant == "Chemistry",
			Aspect = aspectOf(),
		}, clamp(tonumber(source.Opacity) or 0.78, 0.05, 1), source.Labels ~= false, source.ElementColors ~= false
	end

	local simOptions, dotTransparency, labelsEnabled, elementColors = readSettings(settings)
	local sim = Sim.new(simOptions)
	local dotColor = theme.Accent
	local lineColor = theme.AccentSoft or theme.Accent

	local dots, lines = {}, {}
	local function ensureDots(count)
		for index = #dots + 1, count do
			dots[index] = Components.New("Frame", {
				Name = "Dot",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(DOT_SIZE, DOT_SIZE),
				BackgroundColor3 = dotColor,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Active = false,
				Visible = false,
				ZIndex = zIndex,
				Parent = canvas,
			}, { Components.Corner(8) })
		end
	end
	local function ensureLines(count)
		for index = #lines + 1, count do
			local frame = Components.New("Frame", {
				Name = "Link",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(0, 1),
				BackgroundColor3 = lineColor,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Active = false,
				ZIndex = zIndex,
				Parent = canvas,
			})
			-- The gradient runs along the line (left = point A). Transparencies multiply with BackgroundTransparency,
			-- which is how a link fades toward whichever end is farther away.
			local gradient = Instance.new("UIGradient")
			gradient.Transparency = NumberSequence.new(0)
			gradient.Parent = frame
			lines[index] = { Frame = frame, Gradient = gradient }
		end
	end
	ensureDots(options.Preview and 40 or sim:Count())
	ensureLines(sim:LineCapacity())

	local function createLabel(name, font, size)
		return Components.New("TextLabel", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(240, size + 4),
			Position = UDim2.fromOffset(0, 0),
			Font = font,
			TextSize = size,
			Text = "",
			TextColor3 = dotColor,
			TextTransparency = 1,
			Visible = false,
			Active = false,
			ZIndex = zIndex,
			Parent = canvas,
		})
	end
	local formulaLabel = createLabel("Formula", Enum.Font.Code, 14)
	local nameLabel = createLabel("MoleculeName", Enum.Font.Gotham, 10)

	local function paint()
		local size = canvas.AbsoluteSize
		local width, height = size.X, size.Y
		if width < 8 or height < 8 then
			return
		end
		local aspect = width / height
		sim:Project(aspect)
		local points = sim.Points
		ensureDots(#points)

		local solidity = 1 - dotTransparency
		local lineScale = clamp(solidity / 0.22, 0.3, 2.5) * lineBoost -- the Opacity setting scales links the same way as dots
		local time = sim.Time

		for index = 1, #dots do
			local dot = dots[index]
			local point = points[index]
			if point then
				local lock = point.Lock
				local alpha = solidity * (1 - DEPTH_DIM * point.Depth)
				alpha = alpha * (lock > 0 and (1 + 1.2 * lock) or (1 + 0.12 * math.sin(time * 1.3 + point.Phase)))
				local pixels = DOT_SIZE * dotBoost * point.Size * point.Scale * (1 + 0.4 * lock)
				local color = dotColor
				local tint = elementColors and point.Kind and TINTS[point.Kind]
				if tint and lock > 0 and dotColor and dotColor.Lerp then
					color = dotColor:Lerp(tint, TINT_AMOUNT * lock)
				end
				dot.Visible = true
				dot.BackgroundColor3 = color
				dot.BackgroundTransparency = 1 - clamp(alpha * (dotBoost > 1 and 1.15 or 1), 0, 1)
				dot.Size = UDim2.fromOffset(pixels, pixels)
				dot.Position = UDim2.fromOffset(point.X * width, point.Y * height)
			else
				dot.Visible = false
			end
		end

		local count = sim:ComputeLinks(aspect)
		ensureLines(count)
		for index = 1, #lines do
			local slot = lines[index]
			local line = slot.Frame
			if index <= count then
				local link = sim.Links[index]
				local a, b = points[link.A], points[link.B]
				local ax, ay, bx, by = a.X * width, a.Y * height, b.X * width, b.Y * height
				local dx, dy = bx - ax, by - ay
				local length = math.sqrt(dx * dx + dy * dy)
				local mx, my = (ax + bx) / 2, (ay + by) / 2
				if link.Offset ~= 0 and length > 0.001 then
					local push = link.Offset * DOUBLE_BOND_GAP * (a.Scale + b.Scale) * 0.5
					mx, my = mx - dy / length * push, my + dx / length * push
				end
				local alpha
				if link.Bond then
					alpha = BOND_ALPHA * link.Strength * lineScale
				else
					alpha = (LINE_ALPHA_FAR + (LINE_ALPHA_NEAR - LINE_ALPHA_FAR) * link.Strength) * lineScale
				end
				line.BackgroundColor3 = link.Bond and dotColor or lineColor
				line.BackgroundTransparency = 1 - clamp(alpha, 0, 0.9)
				line.Position = UDim2.fromOffset(mx, my)
				line.Size = UDim2.fromOffset(length, (link.Bond and link.Depth < 0.5) and 2 or 1)
				line.Rotation = math.deg(math.atan2(dy, dx))
				slot.Gradient.Transparency = NumberSequence.new(LINE_DEPTH_DIM * a.Depth, LINE_DEPTH_DIM * b.Depth)
			else
				line.BackgroundTransparency = 1
			end
		end

		local label = sim.Label
		if labelsEnabled and label.Alpha > 0.02 then
			local x = width > 200 and clamp(label.X * width, 110, width - 110) or label.X * width
			local y = clamp(label.Y * height, 4, math.max(4, height - 34))
			if formulaLabel.Text ~= label.Text then
				formulaLabel.Text = label.Text
				nameLabel.Text = label.Name
			end
			formulaLabel.TextColor3, nameLabel.TextColor3 = dotColor, dotColor
			formulaLabel.Position = UDim2.fromOffset(x, y)
			nameLabel.Position = UDim2.fromOffset(x, y + 18)
			formulaLabel.TextTransparency = 1 - 0.6 * label.Alpha
			nameLabel.TextTransparency = 1 - 0.38 * label.Alpha
			formulaLabel.Visible, nameLabel.Visible = true, true
		else
			formulaLabel.Visible, nameLabel.Visible = false, false
		end
	end

	local effect
	local function update(newSettings, colors)
		if type(newSettings) == "table" then settings = newSettings end
		simOptions, dotTransparency, labelsEnabled, elementColors = readSettings(settings)
		sim = Sim.new(simOptions)
		dotColor = colors and colors.Accent or theme.Accent
		lineColor = colors and (colors.AccentSoft or colors.Accent) or (theme.AccentSoft or theme.Accent)
		ensureDots(sim:Count())
		ensureLines(sim:LineCapacity())
		if effect and effect.StaticDrawn then
			sim:Pose(aspectOf())
		end
		paint()
	end

	-- The variant can change while the background is on screen (Settings > Effects). Rebuild only the sim; the
	-- dot/link pools are reused and grown, never recreated.
	local function rebuild()
		simOptions, dotTransparency, labelsEnabled, elementColors = readSettings(settings)
		sim = Sim.new(simOptions)
		ensureDots(options.Preview and MAX_POINTS or sim:Count())
		ensureLines(sim:LineCapacity())
		if effect and effect.StaticDrawn then
			sim:Pose(aspectOf())
		end
		paint()
	end

	effect = {
		Name = "Constellation",
		Rate = options.Rate or 20,
		Paused = true,
		StaticDrawn = false,
		IsVisible = function()
			return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X >= 8
		end,
		Step = function(dt)
			sim:Step(dt, aspectOf())
			paint()
		end,
		Degrade = function()
			sim:Degrade()
		end,
		ResetQuality = function()
			sim = Sim.new(simOptions)
			effect.Rate = options.Rate or 20
			if effect.StaticDrawn then sim:Pose(aspectOf()) end
			paint()
		end,
	}
	local handle

	if jk and jk.State and type(jk.State.Subscribe) == "function" then
		local detach = jk.State:Subscribe(Policy.Paths.constellationVariant, function()
			if Policy.ConstellationVariant(jk.State) ~= variant then
				rebuild()
			end
		end)
		scope:OnCleanup(detach)
	end

	local function apply(policy)
		local mode = Policy.BackgroundMode(policy, "Constellations", options.Preview == true)
		canvas.Visible = mode ~= "off"
		effect.StaticDrawn = mode == "static"
		if mode == "static" then
			sim:Pose(aspectOf()) -- one calm frame: a finished molecule, no motion
			paint()
		end
		handle.SetPaused(mode ~= "animated")
	end
	effect.Refresh = apply
	handle = manager:Register(effect, scope)

	-- Static mode (and the first frame in any mode) needs a repaint when layout finishes or the window resizes.
	scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), function()
		if canvas.Visible and (effect.StaticDrawn or handle ~= nil) then
			paint()
		end
	end)
	scope:OnCleanup(function()
		pcall(function() canvas:Destroy() end)
	end)

	apply(manager:Policy())
	return { Canvas = canvas, Handle = handle, Update = update }
end

function Constellation.Mount(parent, jk, theme, scope, options)
	options = options or {}
	local background = theme and theme.BackgroundAnimation
	local rawStyle = type(background) == "table" and background.Style or "Constellations"
	local style = Policy.NormalizeBackgroundStyle(rawStyle) or "Constellations"
	local legacySettings = type(background) == "table" and background or {}
	local settingsKey = ({
		Constellations = "Constellations", ["Space Dust"] = "SpaceDust", ["Star Fall"] = "StarFall",
		Wireframe = "Wireframe", Topography = "Topography", Mosaic = "Mosaic", Gloss = "Gloss",
	})[style]
	local settings = legacySettings[settingsKey]
	if not settings then
		local legacyKey = ({ Constellations = "Constellation", ["Space Dust"] = "Fireflies", ["Star Fall"] = "Starfall", Wireframe = "Waves", Topography = "GrayScott", Mosaic = "Tiles", Gloss = "Bokeh" })[style]
		settings = legacyKey and legacySettings[legacyKey] or nil
	end
	local mountOptions = { ZIndex = options.ZIndex, Settings = settings, Preview = options.Preview == true, Rate = options.Rate }
	if style == "Space Dust" then return ctx.Require("UI/SpaceDust").Mount(parent, jk, theme, scope, mountOptions) end
	if style == "Star Fall" then return ctx.Require("UI/StarFall").Mount(parent, jk, theme, scope, mountOptions) end
	if style == "Wireframe" then return ctx.Require("UI/Wireframe").Mount(parent, jk, theme, scope, mountOptions) end
	if style == "Topography" then return ctx.Require("UI/Topography").Mount(parent, jk, theme, scope, mountOptions) end
	if style == "Mosaic" then return ctx.Require("UI/Mosaic").Mount(parent, jk, theme, scope, mountOptions) end
	if style == "Image" then return ctx.Require("UI/ImageBackground").Mount(parent, jk, theme, scope, mountOptions) end
	if style == "Gloss" then return ctx.Require("UI/GlossBackground").Mount(parent, jk, theme, scope, mountOptions) end
	return mountConstellation(parent, jk, theme, scope, mountOptions)
end

return Constellation
