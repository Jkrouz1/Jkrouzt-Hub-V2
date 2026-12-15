-- Core/StyleChooser: interface style chooser shown after the local intro player finishes.
-- Core/Intro.luau (the original chooser) and Core/IntroPlayer.luau are protected and left byte-for-byte
-- unchanged; Bootstrap calls this module instead so the chooser can be polished externally.
--
-- Persistence (settings.json, via State -> Persistence):
--   settings.ui.style        the selected style (also written by Interface on every style change)
--   settings.ui.skipChooser  true  -> "Don't show this again" was ticked: the chooser is skipped on launch
--                            false -> chooser is shown again next launch with the saved style preselected
--                            nil   -> legacy file from RC6/RC7 (style saved, no flag): chooser stays skipped
local ctx = ...
local StyleChooser = {}

local STYLES = {
	{ Name = "Modern", Blurb = "Floating dock and control center. Smooth and polished." },
	{ Name = "Classic", Blurb = "Compact window with a familiar sidebar layout." },
	{ Name = "Mobile", Blurb = "Touch-first layout with large, easy targets." },
}
local STYLE_NAMES = {}
for _, entry in ipairs(STYLES) do
	STYLE_NAMES[#STYLE_NAMES + 1] = entry.Name
end

local C = {
	Bg = Color3.fromRGB(7, 9, 14),
	Card = Color3.fromRGB(18, 23, 34),
	Row = Color3.fromRGB(25, 31, 44),
	RowOn = Color3.fromRGB(34, 47, 78),
	Border = Color3.fromRGB(77, 96, 135),
	Accent = Color3.fromRGB(116, 159, 255),
	AccentStrong = Color3.fromRGB(72, 112, 225),
	Text = Color3.fromRGB(244, 247, 255),
	Muted = Color3.fromRGB(145, 164, 204),
}

local function make(className, props, parent)
	local object = Instance.new(className)
	for key, value in pairs(props or {}) do
		object[key] = value
	end
	object.Parent = parent
	return object
end
local function safeDestroy(object)
	if object then
		pcall(function()
			object:Destroy()
		end)
	end
end
local function isStyle(name)
	return type(name) == "string" and table.find(STYLE_NAMES, name) ~= nil
end

-- Waits for the intro to end. Never blocks longer than the intro's own 15 s failsafe plus a margin.
local function waitForIntro()
	if ctx.IntroFinished then
		return ctx.IntroEndReason
	end
	local event = ctx.IntroEndedEvent
	local deadline = os.clock() + 16
	while not ctx.IntroFinished and os.clock() < deadline do
		if event and event.Event then
			local done = false
			local connection = event.Event:Connect(function()
				done = true
			end)
			task.wait(math.max(0.05, math.min(0.25, deadline - os.clock())))
			connection:Disconnect()
			if done then
				break
			end
		else
			task.wait(0.05)
		end
	end
	if not ctx.IntroFinished then
		ctx.IntroFinished, ctx.IntroEndReason = true, "timeout"
		if event then
			pcall(function()
				event:Fire("timeout")
			end)
		end
	end
	return ctx.IntroEndReason
end

local function tween(instance, duration, properties, style, direction)
	local ok, animation = pcall(function()
		return game:GetService("TweenService"):Create(
			instance,
			TweenInfo.new(duration, style or Enum.EasingStyle.Quint, direction or Enum.EasingDirection.Out),
			properties
		)
	end)
	if ok and animation then
		animation:Play()
		return animation
	end
	return nil
end

-- Builds the chooser and blocks until the user confirms (or the 45 s timeout selects the preselection).
-- Returns selected, skipNextTime. Always destroys its GUI.
local function showChooser(parent, preselected, startSkip, alive, log)
	pcall(function()
		local stale = parent:FindFirstChild("JkrouztStyleChooser")
		if stale then
			stale:Destroy()
		end
	end)
	local gui = make("ScreenGui", {
		Name = "JkrouztStyleChooser",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 10001,
	}, parent)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)

	-- The backdrop is Active so taps cannot leak into the game while the user chooses.
	local backdrop = make("Frame", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Bg,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = true,
	}, gui)
	make("UIGradient", {
		Rotation = 35,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(8, 11, 20)),
			ColorSequenceKeypoint.new(0.55, Color3.fromRGB(16, 24, 43)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(9, 12, 18)),
		}),
	}, backdrop)

	-- CanvasGroup lets the whole card fade as one unit. Falls back to a Frame if unavailable.
	local okCard, card = pcall(Instance.new, "CanvasGroup")
	local isGroup = okCard and card ~= nil
	if not isGroup then
		card = Instance.new("Frame")
	end
	card.Name = "StyleChooser"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.new(0.92, 0, 0, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundColor3 = C.Card
	card.BorderSizePixel = 0
	card.Parent = backdrop
	if isGroup then
		card.GroupTransparency = 1
	end
	make("UICorner", { CornerRadius = UDim.new(0, 18) }, card)
	make("UIStroke", { Color = C.Border, Transparency = 0.35, Thickness = 1 }, card)
	-- Keeps the card comfortably inside short landscape phones as well as wide desktops.
	make("UISizeConstraint", { MinSize = Vector2.new(260, 0), MaxSize = Vector2.new(440, 10000) }, card)
	local cardScale = make("UIScale", { Scale = 0.96 }, card)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 20),
		PaddingBottom = UDim.new(0, 18),
		PaddingLeft = UDim.new(0, 18),
		PaddingRight = UDim.new(0, 18),
	}, card)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 12),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, card)

	-- Brand block lives in the card's layout, so it can never overlap the options below it.
	local brand = make("Frame", {
		Name = "BrandBlock",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, card)
	make("UIListLayout", {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, brand)
	make("TextLabel", {
		Name = "Brand",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Text = "JKROUZT",
		TextColor3 = C.Text,
		TextSize = 30,
		Font = Enum.Font.GothamBlack,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, brand)
	make("TextLabel", {
		Name = "Subtitle",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
		Text = "CHOOSE YOUR INTERFACE",
		TextColor3 = C.Muted,
		TextSize = 12,
		Font = Enum.Font.GothamMedium,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, brand)

	local selected = preselected
	local skipNext = startSkip == true
	local confirmed = false
	local connections = {}
	local rows = {}
	local rapidTapName, rapidTapCount, rapidTapAt = nil, 0, 0
	local QUICK_TAPS, QUICK_WINDOW = 5, 1.1
	local quickTip -- assigned below the option rows; updated live while the player taps
	local TIP_IDLE = "Quick select: tap one option " .. QUICK_TAPS .. " times in a row, quickly, to choose it instantly without pressing Continue."
	local function paintQuickTip(count, name)
		if not quickTip then return end
		if count and count > 0 and count < QUICK_TAPS then
			quickTip.Text = string.format("Quick select: %d/%d on %s. Keep tapping, or press Continue.", count, QUICK_TAPS, name)
			quickTip.TextColor3 = C.Accent
		else
			quickTip.Text = TIP_IDLE
			quickTip.TextColor3 = C.Muted
		end
	end

	local function paintRows()
		for name, row in pairs(rows) do
			local on = name == selected
			tween(row.Button, 0.14, { BackgroundColor3 = on and C.RowOn or C.Row })
			row.Stroke.Color = on and C.Accent or C.Border
			row.Stroke.Transparency = on and 0.1 or 0.6
			row.Dot.BackgroundTransparency = on and 0 or 1
		end
	end

	for index, entry in ipairs(STYLES) do
		local button = make("TextButton", {
			Name = entry.Name .. "Option",
			LayoutOrder = 10 + index,
			Size = UDim2.new(1, 0, 0, 66),
			BackgroundColor3 = C.Row,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			Active = true,
		}, card)
		make("UICorner", { CornerRadius = UDim.new(0, 12) }, button)
		local rowStroke = make("UIStroke", { Color = C.Border, Transparency = 0.6, Thickness = 1 }, button)
		-- Selection indicator: a ring with a filled dot, readable without relying on colour alone.
		local ring = make("Frame", {
			Name = "Ring",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 14, 0.5, 0),
			Size = UDim2.fromOffset(20, 20),
			BackgroundTransparency = 1,
		}, button)
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, ring)
		make("UIStroke", { Color = C.Accent, Thickness = 2 }, ring)
		local dot = make("Frame", {
			Name = "Dot",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(10, 10),
			BackgroundColor3 = C.Accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, ring)
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)
		make("TextLabel", {
			Name = "Title",
			Position = UDim2.new(0, 46, 0, 9),
			Size = UDim2.new(1, -58, 0, 20),
			BackgroundTransparency = 1,
			Text = entry.Name,
			TextColor3 = C.Text,
			TextSize = 15,
			Font = Enum.Font.GothamBold,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, button)
		make("TextLabel", {
			Name = "Blurb",
			Position = UDim2.new(0, 46, 0, 29),
			Size = UDim2.new(1, -58, 0, 29),
			BackgroundTransparency = 1,
			Text = entry.Blurb,
			TextColor3 = C.Muted,
			TextSize = 11,
			Font = Enum.Font.Gotham,
			TextWrapped = true,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		}, button)
		rows[entry.Name] = { Button = button, Stroke = rowStroke, Dot = dot }
		connections[#connections + 1] = button.Activated:Connect(function()
			if confirmed then return end
			local now = os.clock()
			if rapidTapName == entry.Name and (now - rapidTapAt) <= QUICK_WINDOW then
				rapidTapCount += 1
			else
				rapidTapName, rapidTapCount = entry.Name, 1
			end
			rapidTapAt = now
			selected = entry.Name
			paintRows()
			-- Five taps on the same option within a short window confirm the choice.
			-- This provides a compact-screen fallback without changing the normal Continue flow.
			if rapidTapCount >= QUICK_TAPS then
				confirmed = true
				if quickTip then
					quickTip.Text = "Quick select: " .. entry.Name .. " chosen."
					quickTip.TextColor3 = C.Accent
				end
			else
				paintQuickTip(rapidTapCount, entry.Name)
				-- The streak expires on its own; show the idle tip again once the window has passed.
				local stamp = rapidTapAt
				task.delay(QUICK_WINDOW + 0.05, function()
					if not confirmed and rapidTapAt == stamp then
						rapidTapName, rapidTapCount = nil, 0
						paintQuickTip(0)
					end
				end)
			end
		end)
	end

	-- Visible explanation of the five-quick-taps shortcut (it used to be an undocumented gesture).
	quickTip = make("TextLabel", {
		Name = "QuickSelectTip",
		LayoutOrder = 29,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = TIP_IDLE,
		TextColor3 = C.Muted,
		TextSize = 11,
		Font = Enum.Font.Gotham,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
	}, card)

	-- "Don't show this again" checkbox, below the options.
	local check = make("TextButton", {
		Name = "DontShowAgain",
		LayoutOrder = 30,
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		Active = true,
	}, card)
	local box = make("Frame", {
		Name = "Box",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 2, 0.5, 0),
		Size = UDim2.fromOffset(22, 22),
		BackgroundColor3 = C.Row,
		BorderSizePixel = 0,
	}, check)
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, box)
	local boxStroke = make("UIStroke", { Color = C.Border, Thickness = 1.5 }, box)
	-- Native-drawn tick (UI/Icon): no font glyph. Hidden until the box is ticked.
	local tickIcon = ctx.Require("UI/Icon").Create(box, { Name = "Tick", Kind = "check", Size = 16, Color = Color3.new(1, 1, 1), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = (box.ZIndex or 1) + 1 })
	tickIcon.SetTransparency(1)
	make("TextLabel", {
		Name = "Label",
		Position = UDim2.new(0, 34, 0, 0),
		Size = UDim2.new(1, -36, 1, 0),
		BackgroundTransparency = 1,
		Text = "Don't show this again",
		TextColor3 = C.Text,
		TextSize = 13,
		Font = Enum.Font.GothamMedium,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, check)
	local function paintCheck()
		tween(box, 0.12, { BackgroundColor3 = skipNext and C.AccentStrong or C.Row })
		boxStroke.Color = skipNext and C.Accent or C.Border
		tickIcon.SetTransparency(skipNext and 0 or 1)
	end
	connections[#connections + 1] = check.Activated:Connect(function()
		if confirmed then
			return
		end
		skipNext = not skipNext
		paintCheck()
	end)
	make("TextLabel", {
		Name = "Hint",
		LayoutOrder = 31,
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
		Text = "You can switch styles any time from Settings.",
		TextColor3 = C.Muted,
		TextSize = 11,
		Font = Enum.Font.Gotham,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	}, card)

	local go = make("TextButton", {
		Name = "ContinueButton",
		LayoutOrder = 32,
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundColor3 = C.AccentStrong,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Text = "Continue",
		TextColor3 = Color3.new(1, 1, 1),
		TextSize = 15,
		Font = Enum.Font.GothamBold,
		Active = true,
	}, card)
	make("UICorner", { CornerRadius = UDim.new(0, 12) }, go)
	connections[#connections + 1] = go.Activated:Connect(function()
		confirmed = true
	end)

	paintRows()
	paintCheck()

	-- Entrance: backdrop fades over the game, the card eases in.
	tween(backdrop, 0.28, { BackgroundTransparency = 0.04 })
	if isGroup then
		tween(card, 0.32, { GroupTransparency = 0 })
	end
	tween(cardScale, 0.34, { Scale = 1 }, Enum.EasingStyle.Back)

	local deadline = os.clock() + 45
	while not confirmed and os.clock() < deadline and gui.Parent and alive() do
		task.wait(0.05)
	end
	local timedOut = not confirmed

	-- Exit: short fade so the chosen interface's own entrance animation takes over smoothly.
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	if gui.Parent then
		tween(backdrop, 0.22, { BackgroundTransparency = 1 })
		if isGroup then
			tween(card, 0.2, { GroupTransparency = 1 })
		end
		tween(cardScale, 0.2, { Scale = 0.97 })
		task.wait(0.24)
	end
	safeDestroy(gui)
	if timedOut then
		log:Info("StyleChooser", "no confirmation; continuing with %s and not changing the saved preference", selected)
	end
	return selected, skipNext, not timedOut
end

-- Returns the style name to start with. `alive()` reports whether this boot is still the current runtime.
function StyleChooser.Run(config, state, capabilities, log, alive)
	alive = alive or function()
		return true
	end
	local configured = (config.UI and config.UI.Style) or "Mobile"
	if not isStyle(configured) then
		configured = "Mobile"
	end
	if config.Intro and config.Intro.Enabled then
		waitForIntro()
	end
	if not alive() then
		return nil
	end

	local saved = state and state:Get("settings.ui.style")
	local skipFlag = state and state:Get("settings.ui.skipChooser")
	if isStyle(saved) and skipFlag ~= false then
		config.UI.Style = saved
		log:Info("StyleChooser", "using saved interface style %s; chooser skipped", saved)
		return saved
	end

	local okParent, parent = capabilities:Get("Rendering"):Invoke("GetGuiParent")
	if not okParent or not parent then
		log:Warn("StyleChooser", "no GUI parent for the style chooser; using configured style")
		return isStyle(saved) and saved or configured
	end

	local preselected = isStyle(saved) and saved or configured
	local okShow, selected, skipNext, confirmed = pcall(showChooser, parent, preselected, skipFlag == true, alive, log)
	if not okShow then
		pcall(function()
			local stale = parent:FindFirstChild("JkrouztStyleChooser")
			if stale then
				stale:Destroy()
			end
		end)
		log:Warn("StyleChooser", "style chooser failed safely; continuing with %s: %s", preselected, tostring(selected))
		return preselected
	end
	if not alive() then
		return nil
	end
	config.UI.Style = selected
	if confirmed and state and type(state.Set) == "function" then
		pcall(function()
			state:Set("settings.ui.style", selected)
			state:Set("settings.ui.skipChooser", skipNext == true)
		end)
		log:Info("StyleChooser", "style selected: %s (don't show again: %s)", selected, tostring(skipNext == true))
	elseif not confirmed and state and type(state.Set) == "function" then
		-- Interface persists the active style for every run; without an explicit false a legacy-style
		-- "style saved, no flag" file would silently suppress the chooser after a timeout.
		pcall(function()
			state:Set("settings.ui.skipChooser", false)
		end)
	end
	return selected
end

return StyleChooser
