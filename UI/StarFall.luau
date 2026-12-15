-- UI/Starfall: atmospheric falling-star sky with depth layers, twinkle and occasional comet streaks.
-- Rendering only: motion, layering and spawn rules live in Core/StarfallSim (pure, tested). A fixed pool of Frames is created at
-- mount (stars + a three-comet pool); the step only repositions and recolors them, so nothing is created per frame.
-- Registered with the shared EffectManager like every background: one Heartbeat for all effects, paused while hidden, static
-- (single still frame, no comets) under reduced motion, degraded then stopped by the performance governor.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local Sim = ctx.Require("Core/StarfallSim")
local Starfall = {}
local function clamp(value, low, high) return math.min(high, math.max(low, value)) end

local function onScreen(gui)
	local node = gui
	while node do
		if node:IsA("GuiObject") and not node.Visible then return false end
		if node:IsA("LayerCollector") then return node.Enabled and node.Parent ~= nil end
		node = node.Parent
	end
	return false
end

function Starfall.Mount(parent, jk, theme, scope, options)
	options = options or {}
	local sim = Sim.new({ Settings = options.Settings })
	local z = options.ZIndex or 1
	local canvas = Components.New("Frame", { Name = "Starfall", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = z, Active = false, ClipsDescendants = true, Parent = parent })
	local colorA, colorB, colorSoft = theme.Accent, theme.AccentStrong or theme.Accent, theme.AccentSoft or theme.Accent

	-- fixed pools -------------------------------------------------------------------------------------------------
	local poolCount = options.Preview and Sim.MAX_STARS or sim.Settings.Density
	local stars = {}
	for index = 1, poolCount do
		local halo = Components.New("Frame", { Name = "Glow", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(6, 6), BackgroundColor3 = colorSoft, BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, Active = false, ZIndex = z, Parent = canvas }, { Components.Corner(12) })
		local dot = Components.New("Frame", { Name = "Star", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(2, 2), BackgroundColor3 = colorA, BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, Active = false, ZIndex = z + 1, Parent = canvas }, { Components.Corner(6) })
		stars[index] = { Root = dot, Halo = halo, Shown = false }
	end
	local comets = {}
	for index = 1, Sim.MAX_COMETS do
		local glow = Components.New("Frame", { Name = "CometGlow", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(10, 10), BackgroundColor3 = colorSoft, BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, Active = false, ZIndex = z, Parent = canvas }, { Components.Corner(12) })
		local trail = Components.New("Frame", { Name = "CometTrail", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(0, 2), BackgroundColor3 = colorSoft, BackgroundTransparency = 0, BorderSizePixel = 0, Visible = false, Active = false, ZIndex = z + 1, Parent = canvas }, {
			Components.Corner(2),
			Components.New("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }) }),
		})
		local head = Components.New("Frame", { Name = "CometHead", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(3, 3), BackgroundColor3 = colorA, BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, Active = false, ZIndex = z + 2, Parent = canvas }, { Components.Corner(6) })
		comets[index] = { Glow = glow, Trail = trail, Head = head, Shown = false }
	end

	local degraded = false
	local function draw()
		local width, height = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
		if width < 8 or height < 8 then return end
		local s = sim.Settings
		local visibleBase = 1 - s.Opacity -- Opacity is stored as a transparency base for every background style
		local time = sim.Time
		for index, item in ipairs(stars) do
			local star = sim.Stars[index]
			if star and star.Active and index <= s.Density then
				local envelope = Sim.Envelope(star)
				local twinkle = Sim.Twinkle(star, time, s.Twinkle)
				local visible = visibleBase * star.Alpha * envelope * twinkle
				if visible > 0.015 then
					local size = math.max(1, star.Size * (0.85 + 0.15 * twinkle))
					item.Root.Visible = true
					item.Root.Position = UDim2.fromOffset(star.X * width, star.Y * height)
					item.Root.Size = UDim2.fromOffset(size, size)
					item.Root.BackgroundColor3 = colorA:Lerp(colorB, star.Mix * s.Variation)
					item.Root.BackgroundTransparency = clamp(1 - visible, 0.02, 0.99)
					if s.Glow > 0 and not degraded then
						local haloSize = size * (2 + s.Glow * 3)
						item.Halo.Visible = true
						item.Halo.Position = item.Root.Position
						item.Halo.Size = UDim2.fromOffset(haloSize, haloSize)
						item.Halo.BackgroundColor3 = item.Root.BackgroundColor3
						item.Halo.BackgroundTransparency = clamp(1 - visible * s.Glow * 0.4, 0.7, 1)
					else
						item.Halo.Visible = false
					end
				else
					item.Root.Visible = false; item.Halo.Visible = false
				end
			else
				item.Root.Visible = false; item.Halo.Visible = false
			end
		end
		for index, item in ipairs(comets) do
			local comet = sim.Comets[index]
			if comet.Active and s.CometRate > 0 then
				local alpha = Sim.CometAlpha(comet) * visibleBase * 1.5
				local length = comet.Length * height
				local px, py = comet.X * width, comet.Y * height
				local dx, dy = comet.Dx * width, comet.Dy * height
				local norm = math.max(1e-6, math.sqrt(dx * dx + dy * dy))
				local ux, uy = dx / norm, dy / norm
				item.Head.Visible = true
				item.Head.Position = UDim2.fromOffset(px, py)
				item.Head.Size = UDim2.fromOffset(comet.Size, comet.Size)
				item.Head.BackgroundColor3 = colorA
				item.Head.BackgroundTransparency = clamp(1 - alpha, 0.03, 1)
				item.Trail.Visible = true
				item.Trail.Position = UDim2.fromOffset(px - ux * length / 2, py - uy * length / 2)
				item.Trail.Size = UDim2.fromOffset(length, math.max(1, comet.Size * 0.5))
				item.Trail.Rotation = math.deg(math.atan2(uy, ux))
				item.Trail.BackgroundColor3 = colorSoft
				item.Trail.BackgroundTransparency = clamp(1 - alpha * 0.85, 0.05, 1)
				local show = s.Glow > 0 and not degraded
				item.Glow.Visible = show
				if show then
					item.Glow.Position = item.Head.Position
					item.Glow.Size = UDim2.fromOffset(comet.Size * 4, comet.Size * 4)
					item.Glow.BackgroundColor3 = colorSoft
					item.Glow.BackgroundTransparency = clamp(1 - alpha * s.Glow * 0.5, 0.6, 1)
				end
			else
				item.Head.Visible = false; item.Trail.Visible = false; item.Glow.Visible = false
			end
		end
	end

	local effect = { Name = "Background:Starfall", Rate = 15, Paused = true, StaticDrawn = false, IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end }
	effect.Step = function(dt)
		sim:Step(dt)
		draw()
	end
	effect.Degrade = function() degraded = true; effect.Rate = 8 end

	local function update(nextSettings, colors)
		sim:Configure(nextSettings)
		colorA = colors and colors.Accent or theme.Accent
		colorB = colors and (colors.AccentStrong or colors.Accent) or (theme.AccentStrong or theme.Accent)
		colorSoft = colors and colors.AccentSoft or theme.AccentSoft or colorA
		degraded = false
		draw()
	end

	local handle = EffectManager.Get(jk):Register(effect, scope)
	local function apply(policy)
		local mode = Policy.BackgroundMode(policy, "Star Fall", options.Preview == true)
		canvas.Visible = mode ~= "off"
		effect.StaticDrawn = mode == "static"
		if mode == "static" then
			for _, comet in ipairs(sim.Comets) do comet.Active = false end -- a still frame never contains a comet mid-flight
			draw()
		end
		handle.SetPaused(mode ~= "animated")
	end
	effect.Refresh = apply
	scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), function() if effect.StaticDrawn then draw() end end)
	scope:OnCleanup(function() pcall(function() canvas:Destroy() end) end)
	apply(EffectManager.Get(jk):Policy())
	return { Canvas = canvas, Handle = handle, Update=update }
end
return Starfall
