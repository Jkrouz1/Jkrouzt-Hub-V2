-- UI/EffectsPanel: Settings section for visual effects and motion. Every control maps to behavior that exists:
--   Visual effects      master switch for everything below            (live for the constellation/pulse, rebuild for depth)
--   Constellation       drifting background points                    (live)
--   Constellations card chemistry on/off or a stronger plain web      (live, settings.ui.effects.constellationVariant)
--   Tab pulse           outline pulse on tab switch, Modern/Classic   (live)
--   Surface depth       subtle gradient on cards, not on built-in Default (applies on interface rebuild)
--   Reduce motion       Follow system / On / Off                      (live; On freezes the constellation to a still frame)
-- Values are plain booleans under settings.ui.effects.* (see Core/EffectPolicy) and settings.ui.reduceMotion.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local ThemeStore = ctx.Require("Core/ThemeStore")
local BackgroundMount = ctx.Require("UI/Constellation")
local Lifecycle = ctx.Require("Core/Lifecycle")

local Panel = {}

local ROW = 50

-- Keep the active-style lookup identical everywhere in this panel. The explicit
-- saved background choice wins; otherwise the active theme is consulted, with
-- EffectPolicy providing the Constellations default.
local function resolveActiveBackground(state, log)
	local selectedTheme = ThemeStore.Resolve(state, log)
	local themeStyle = selectedTheme and selectedTheme.BackgroundAnimation and selectedTheme.BackgroundAnimation.Style
	return Policy.ResolveBackgroundStyle(state, themeStyle)
end

function Panel.Render(parent, jk, theme, scope, order)
	local state = jk.State
	local manager = EffectManager.Get(jk)
	local uis = jk.Services and jk.Services.UserInputService
	-- Show what the user saved, not the master-combined policy value (so turning the master off does not make the others look off).
	local function savedFlag(key)
		local value = state:Get(Policy.Paths[key])
		if type(value) == "boolean" then
			return value
		end
		return Policy.Defaults[key]
	end

	Components.Section(parent, {
		Name = "EffectsHeading", Title = "EFFECTS & MOTION",
		Description = "Subtle ambience and micro-interactions. Turn everything off here, or just reduce motion.",
		Size = UDim2.new(1, -4, 0, 42),
	}).LayoutOrder = order
	order = order + 1

	local rows = {
		{ "enabled", "Visual effects", "Master switch. Off disables every effect on this page and the depth gradient.", true },
		{ "constellation", "Animated background", "Master switch for the animated background (any style chosen below). Off shows a plain surface.", false },
		{ "pulse", "Tab selection pulse", "Brief outline when switching tabs (Modern and Classic).", false },
		{ "depth", "Surface depth", "Soft shading on cards. Not applied to the built-in Default theme.", true },
	}
	local height = 10 + #rows * ROW + ROW + 62
	local card = Components.Card(parent, { Name = "EffectsControls", Size = UDim2.new(1, -4, 0, height), BackgroundColor3 = theme.Surface2 or theme.Surface, StrokeTransparency = 0.65, Radius = 7 })
	card.LayoutOrder = order
	order = order + 1

	local function refreshInterface()
		if jk.UI and jk.UI.Regenerate and jk.UI.GetStyle then
			local ok, err = jk.UI:Regenerate(jk.UI:GetStyle())
			if not ok then
				jk.Log:Warn("Effects", "interface refresh failed: %s", tostring(err))
			end
		end
	end

	local function label(parentFrame, value, size, position, color, textSize, wrap)
		return Components.Label({
			Parent = parentFrame, Text = value, Size = size, Position = position, TextColor3 = color, TextSize = textSize,
			TextWrapped = wrap == true, TextYAlignment = wrap and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
		})
	end

	for index, row in ipairs(rows) do
		local key, title, description, needsRebuild = row[1], row[2], row[3], row[4]
		local top = 10 + (index - 1) * ROW
		label(card, title, UDim2.new(1, -90, 0, 16), UDim2.fromOffset(12, top), theme.Text, 10)
		label(card, description, UDim2.new(1, -90, 0, 26), UDim2.fromOffset(12, top + 17), theme.Muted, 9, true)
		local toggle = Components.Toggle(card, {
			Name = "Effect_" .. key, Value = savedFlag(key),
			Width = 46, Height = 24,
			OnChanged = function(value)
				state:Set(Policy.Paths[key], value)
				if needsRebuild then
					refreshInterface()
				end
			end,
		}, scope)
		toggle.Root.AnchorPoint = Vector2.new(1, 0)
		toggle.Root.Position = UDim2.new(1, -12, 0, top + 4)
	end

	-- reduced motion: Follow system / On / Off
	local motionTop = 10 + #rows * ROW
	label(card, "Reduce motion", UDim2.new(1, -170, 0, 16), UDim2.fromOffset(12, motionTop), theme.Text, 10)
	label(card, "On shows the background as a still image and disables pulses.", UDim2.new(1, -170, 0, 26), UDim2.fromOffset(12, motionTop + 17), theme.Muted, 9, true)
	local override = state:Get(Policy.Paths.reduceMotion)
	local current = type(override) == "boolean" and (override and "on" or "off") or "auto"
	local dropdown = Components.Dropdown(card, {
		Name = "ReduceMotion", Value = current, Width = 140, Height = 28, MaxPopupHeight = 120, UserInputService = uis,
		Options = { { Label = "Follow system", Value = "auto" }, { Label = "On", Value = "on" }, { Label = "Off", Value = "off" } },
		OnChanged = function(value)
			state:Set(Policy.Paths.reduceMotion, value == "on" and true or value == "off" and false or nil)
		end,
	}, scope)
	dropdown.Root.AnchorPoint = Vector2.new(1, 0)
	dropdown.Root.Position = UDim2.new(1, -12, 0, motionTop + 8)
	dropdown.Root.Size = UDim2.fromOffset(140, 28)

	-- live status: what is actually happening right now (not just what is configured)
	local status = label(card, "", UDim2.new(1, -24, 0, 54), UDim2.new(0, 12, 1, -58), theme.Faint, 9, true)
	local function describe()
		local p = manager:Policy()
		local lines = {}
		lines[#lines + 1] = "Reduced motion is " .. (p.Reduced and "ON" or "off") .. (p.ReducedSource == "system" and " (from the system setting)" or " (set here)") .. "."
		local running = manager:Status()
		local selectedTheme = ThemeStore.Resolve(state, jk.Log)
		local selected = Policy.ResolveBackgroundStyle(state, selectedTheme and selectedTheme.BackgroundAnimation and selectedTheme.BackgroundAnimation.Style)
		if not p.Enabled then
			lines[#lines + 1] = "Background: off (visual effects master switch)."
		elseif p.Reduced then
			lines[#lines + 1] = "Background: " .. tostring(Policy.BackgroundLabels[selected] or selected) .. " held static (reduced motion)."
		else
			lines[#lines + 1] = "Background: " .. tostring(Policy.BackgroundLabels[selected] or selected) .. " runs while the window is visible."
		end
		status.Text = table.concat(lines, "\n")
	end
	describe()
	local detach = manager:Subscribe(function()
		if status.Parent then
			describe()
		end
	end)
	scope:OnCleanup(detach)

	order = Panel.RenderBackgroundSelector(parent, jk, theme, scope, order, refreshInterface)


	local function addCard(name, title, description, cardHeight)
		local item = Components.Card(parent, { Name = name, Size = UDim2.new(1, -4, 0, cardHeight), BackgroundColor3 = theme.Surface2 or theme.Surface, StrokeTransparency = 0.65, Radius = 7 })
		item.LayoutOrder = order
		order = order + 1
		Components.Label({ Parent = item, Text = string.upper(title), Size = UDim2.new(1, -174, 0, 16), Position = UDim2.fromOffset(12, 10), TextSize = 10, Font = Components.Font.Bold, TextColor3 = theme.Text })
		Components.Label({ Parent = item, Text = description, Size = UDim2.new(1, -174, 0, 34), Position = UDim2.fromOffset(12, 29), TextSize = 9, TextWrapped = true, TextColor3 = theme.Muted, TextYAlignment = Enum.TextYAlignment.Top })
		return item
	end
	local function addDropdown(parentFrame, name, path, fallback, options, y, height)
		local value = state:Get(path)
		local valid = false
		for _, option in ipairs(options) do if option.Value == value then valid = true; break end end
		if not valid then value = fallback end
		local control = Components.Dropdown(parentFrame, { Name = name, Value = value, Width = 148, Height = height or 28, MaxPopupHeight = 150, UserInputService = uis, Options = options, OnChanged = function(nextValue) state:Set(path, nextValue) end }, scope)
		control.Root.AnchorPoint = Vector2.new(1, 0)
		control.Root.Position = UDim2.new(1, -12, 0, y)
		return control
	end
	-- Build only the settings card for the currently applied background.
	-- This is intentionally construction-time selection (not Visible toggling):
	-- unrelated cards do not exist in the UI tree and cannot consume list space.
	local activeBackground = resolveActiveBackground(state, jk.Log)
	local activeLabel = Policy.BackgroundLabels[activeBackground] or activeBackground
	Components.Section(parent, {
		Name = "ActiveBackgroundSettingsHeading", Title = "ACTIVE BACKGROUND SETTINGS",
		Description = "Showing settings for " .. tostring(activeLabel) .. ". Apply another background above to switch these controls.",
		Size = UDim2.new(1, -4, 0, 42),
	}).LayoutOrder = order
	order = order + 1

	local settingsBuilders = {}
	settingsBuilders.Constellations = function()
		local backgroundCard = addCard("ConstellationSettings", "Constellations", "Chemistry assembles molecules. Constellation only keeps just the web. Strong: denser, brighter web.", 112)
		addDropdown(backgroundCard, "ConstellationVariant", Policy.Paths.constellationVariant, Policy.ConstellationVariantDefault, {
			{ Label = Policy.ConstellationVariantLabels.Chemistry, Value = "Chemistry" },
			{ Label = Policy.ConstellationVariantLabels.Plain, Value = "Plain" },
			{ Label = Policy.ConstellationVariantLabels.Strong, Value = "Strong" },
		}, 24, 28)
	end

	settingsBuilders.Image = function()
		local imageCard = addCard("ImageBackgroundSettings", "Image Background", "Choose one of the bundled backgrounds or provide a local PNG/JPG path through your executor workspace.", 174)
		addDropdown(imageCard, "ImageBackgroundAsset", "settings.ui.effects.imageAsset", "Main", {
			{ Label = "Main", Value = "Main" }, { Label = "Gradient", Value = "Gradient" },
			{ Label = "Grid", Value = "Grid" }, { Label = "Mesh", Value = "Mesh" },
			{ Label = "Particles", Value = "Particles" }, { Label = "Custom file", Value = "Custom" },
		}, 24, 28)
		addDropdown(imageCard, "ImageBackgroundFit", "settings.ui.effects.imageFit", "Cover", {
			{ Label = "Cover", Value = "Cover" }, { Label = "Fit", Value = "Fit" },
			{ Label = "Stretch", Value = "Stretch" }, { Label = "Tile", Value = "Tile" },
		}, 62, 28)
		Components.Label({ Parent = imageCard, Text = "CUSTOM IMAGE FILE PATH", Size = UDim2.new(1, -24, 0, 14), Position = UDim2.fromOffset(12, 98), TextSize = 9, TextColor3 = theme.Faint })
		local customImagePath = state:Get("settings.ui.effects.imageCustomPath")
		if type(customImagePath) ~= "string" then customImagePath = "" end
		local customPathInput = Components.TextInput(imageCard, {
			Name = "ImageBackgroundCustomPath", Width = 240, Height = 30, Value = customImagePath,
			Placeholder = "Jkrouzt/Assets/Custom/background.png", MaxLength = 512,
			Validate = function(value) return value == "" or (not value:match("^https?://") and #value <= 512) end,
			OnChanged = function(value)
				state:Set("settings.ui.effects.imageCustomPath", value)
				if state:Get("settings.ui.effects.imageAsset") == "Custom" then refreshInterface() end
			end,
		}, scope)
		customPathInput.Root.Position = UDim2.fromOffset(12, 116)
		Components.Label({ Parent = imageCard, Text = "Local files only • PNG / JPG / JPEG • no remote URLs", Size = UDim2.new(1, -24, 0, 14), Position = UDim2.fromOffset(12, 148), TextSize = 8, TextColor3 = theme.Faint })
	end

	settingsBuilders["Space Dust"] = function()
		local backgroundCard = addCard("SpaceDustSettings", "Space Dust", "Floating motes, glitter streams and soft nebula particles.", 112)
		addDropdown(backgroundCard, "SpaceDustMode", "settings.ui.effects.dustMode", "Dust", { { Label = "Dust", Value = "Dust" }, { Label = "Stream", Value = "Stream" }, { Label = "Nebula", Value = "Nebula" } }, 24, 28)
		addDropdown(backgroundCard, "SpaceDustDirection", "settings.ui.effects.dustFlowDirection", "Both", { { Label = "Both directions", Value = "Both" }, { Label = "Left to right", Value = "LeftToRight" }, { Label = "Right to left", Value = "RightToLeft" } }, 62, 26)
	end

	settingsBuilders["Star Fall"] = function()
		local backgroundCard = addCard("StarFallSettings", "Star Fall", "Falling stars, layered streaks and occasional comets.", 100)
		Components.Label({ Parent = backgroundCard, Text = "Comets", Size = UDim2.new(1, -100, 0, 18), Position = UDim2.fromOffset(12, 69), TextSize = 9, TextColor3 = theme.Text })
		local comets = state:Get("settings.ui.effects.starFallComets")
		if type(comets) ~= "boolean" then comets = true end
		local cometToggle = Components.Toggle(backgroundCard, { Name = "StarFallComets", Value = comets, Width = 46, Height = 24, OnChanged = function(value) state:Set("settings.ui.effects.starFallComets", value) end }, scope)
		cometToggle.Root.AnchorPoint = Vector2.new(1, 0)
		cometToggle.Root.Position = UDim2.new(1, -12, 0, 65)
	end

	settingsBuilders.Wireframe = function()
		local backgroundCard = addCard("WireframeSettings", "Wireframe", "Interference surfaces with five wave geometries and palette choices.", 146)
		addDropdown(backgroundCard, "WireframeMode", "settings.ui.effects.wireframeMode", "Silk", { { Label = "Silk", Value = "Silk" }, { Label = "Helix", Value = "Helix" }, { Label = "Bubble", Value = "Bubble" }, { Label = "Fluid", Value = "Fluid" }, { Label = "Pulse", Value = "Pulse" } }, 24, 28)
		addDropdown(backgroundCard, "WireframePalette", "settings.ui.effects.wireframePalette", "Ocean", { { Label = "Ocean", Value = "Ocean" }, { Label = "Aurora", Value = "Aurora" }, { Label = "Ember", Value = "Ember" }, { Label = "Mono", Value = "Mono" } }, 68, 28)
	end

	settingsBuilders.Topography = function()
		local backgroundCard = addCard("TopographySettings", "Topography", "Spectral terrain with contour, aurora, neon and caustic treatments.", 100)
		addDropdown(backgroundCard, "TopographyStyle", "settings.ui.effects.topographyStyle", "Lines", { { Label = "Lines", Value = "Lines" }, { Label = "Aurora", Value = "Aurora" }, { Label = "Neon", Value = "Neon" }, { Label = "Caustic", Value = "Caustic" } }, 25, 28)
	end

	settingsBuilders.Mosaic = function()
		local backgroundCard = addCard("MosaicSettings", "Mosaic", "A crystalline tile field with four distinct geometric palettes.", 100)
		addDropdown(backgroundCard, "MosaicMode", "settings.ui.effects.mosaicMode", "Hex", { { Label = "Hex", Value = "Hex" }, { Label = "Crystal", Value = "Crystal" }, { Label = "Bright", Value = "Bright" }, { Label = "Dark", Value = "Dark" } }, 25, 28)
	end

	settingsBuilders.Gloss = function()
		local info = Components.Info(parent, {
			Name = "GlossSettingsInfo", Title = "GLOSS SETTINGS",
			Description = "Adjust Gloss shape, mood, haze, dust and light density in Theme Editor → Background Animation.",
			Size = UDim2.new(1, -4, 0, 64), BackgroundColor3 = theme.Surface2 or theme.Surface,
		})
		info.LayoutOrder = order
		order = order + 1
	end

	local buildActiveSettings = settingsBuilders[activeBackground]
	if buildActiveSettings then
		buildActiveSettings()
	else
		local info = Components.Info(parent, {
			Name = "BackgroundSettingsFallback", Title = tostring(activeLabel):upper(),
			Description = "No additional controls are available for this background in the Effects panel.",
			Size = UDim2.new(1, -4, 0, 64), BackgroundColor3 = theme.Surface2 or theme.Surface,
		})
		info.LayoutOrder = order
		order = order + 1
	end

	return order
end

-- Background style selector: pick a style, preview it live in place, then apply. Uses the existing effect architecture only:
-- the preview is a normal Constellation.Mount(Preview) owned by a child Scope (destroyed on every change and on panel teardown),
-- and Apply writes settings.ui.effects.background, which Interface reads when it rebuilds the renderer.
function Panel.RenderBackgroundSelector(parent, jk, theme, scope, order, refreshInterface)
	local state = jk.State
	local choices = {}
	for _, style in ipairs(Policy.BackgroundStyles) do choices[#choices + 1] = { style, Policy.BackgroundLabels[style] } end
	local function savedChoice()
		return resolveActiveBackground(state, jk.Log)
	end
	local pending = savedChoice()

	Components.Section(parent, {
		Name = "BackgroundHeading", Title = "BACKGROUND STYLE",
		Description = "Choose the animated background. Theme Editor still offers per-style fine tuning for custom themes.",
		Size = UDim2.new(1, -4, 0, 42),
	}).LayoutOrder = order
	order = order + 1
	local card = Components.Card(parent, { Name = "BackgroundSelector", Size = UDim2.new(1, -4, 0, 326), BackgroundColor3 = theme.Surface2 or theme.Surface, StrokeTransparency = 0.65, Radius = 7 })
	card.LayoutOrder = order
	order = order + 1

	local tiles = {}
	local previewFrame = Components.New("Frame", { Name = "BackgroundPreview", Position = UDim2.fromOffset(12, 162), Size = UDim2.new(1, -24, 0, 76), BackgroundColor3 = theme.Surface, BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 2, Parent = card }, { Components.Corner(6), Components.Stroke(theme.Border, 0.6, 1) })
	local caption = Components.Label({ Parent = card, Name = "PreviewCaption", Text = "", Size = UDim2.new(1, -24, 0, 30), Position = UDim2.fromOffset(12, 242), TextSize = 9, TextColor3 = theme.Muted, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })
	local applyButton
	local previewScope
	local function labelOf(key) for _, c in ipairs(choices) do if c[1] == key then return c[2] end end return key end

	local function mountPreview()
		if previewScope then previewScope:Destroy() end
		previewScope = Lifecycle.Scope.new("EffectsPanel/BackgroundPreview", jk.Log)
		local selection = ThemeStore.Resolve(state, jk.Log)
		local animation = ThemeStore.NormalizeBackground(selection and selection.BackgroundAnimation)
		animation.Style = pending
		local previewTheme = setmetatable({ BackgroundAnimation = animation }, { __index = theme })
		local okMount, err = pcall(BackgroundMount.Mount, previewFrame, jk, previewTheme, previewScope, { ZIndex = previewFrame.ZIndex + 1, Preview = true })
		if not okMount and jk.Log then jk.Log:Warn("Effects", "background preview failed: %s", tostring(err)) end
	end
	scope:OnCleanup(function() if previewScope then previewScope:Destroy(); previewScope = nil end end)

	local function paintTiles()
		local active = savedChoice()
		for key, button in pairs(tiles) do
			local selected = key == pending
			button.BackgroundColor3 = selected and theme.AccentStrong or theme.Surface3
			button.TextColor3 = selected and (theme.White or theme.Text) or theme.Text
			button.Text = labelOf(key) .. (key == active and "  (active)" or "")
		end
		local dirty = pending ~= active
		if applyButton then
			applyButton.Active = dirty
			applyButton.BackgroundTransparency = dirty and 0 or 0.55
			applyButton.Text = dirty and "APPLY BACKGROUND" or "BACKGROUND APPLIED"
		end
		caption.Text = "Previewing: " .. labelOf(pending) .. (dirty and ". Press Apply to use it." or ". This is the active background.")
	end

	Components.Label({ Parent = card, Text = "STYLE", Size = UDim2.new(1, -24, 0, 14), Position = UDim2.fromOffset(12, 8), TextSize = 9, Font = Components.Font.Bold, TextColor3 = theme.Faint })
	for index, choice in ipairs(choices) do
		local col, row = (index - 1) % 2, math.floor((index - 1) / 2)
		local button = Components.Button({
			Name = "Background_" .. choice[1], Text = choice[2], TextSize = 10, Size = UDim2.new(0.5, -16, 0, 28),
			Position = UDim2.new(col * 0.5, col == 0 and 12 or 4, 0, 26 + row * 32), Parent = card, BackgroundColor3 = theme.Surface3, HoverColor = theme.Surface4, TextColor3 = theme.Text,
		}, function()
			if pending ~= choice[1] then
				pending = choice[1]
				paintTiles()
				mountPreview()
			end
		end, scope)
		tiles[choice[1]] = button
	end
	applyButton = Components.Button({
		Name = "ApplyBackground", Text = "APPLY BACKGROUND", TextSize = 10, Size = UDim2.new(1, -24, 0, 30), Position = UDim2.fromOffset(12, 284),
		Parent = card, BackgroundColor3 = theme.AccentStrong, HoverColor = theme.Accent, TextColor3 = theme.White or theme.Text,
	}, function()
		if pending == savedChoice() then return end
		state:Set(Policy.Paths.background, pending)
		refreshInterface()
	end, scope)
	paintTiles()
	mountPreview()
	return order
end

return Panel
