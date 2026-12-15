-- UI/Notifications: dynamic, scoped toast notifications.
-- Backward-compatible call shape: Push(title, text, level, duration, options).
-- Options may include ActionText, OnAction, Progress (0..1), NotificationKey, CanSuppress, and Critical. Only Info/Success toasts can be suppressed; warnings/errors remain visible.
-- Toasts never capture input unless they expose an explicit action button; only that button is interactive.
local ctx = ...
local C = ctx.Require("UI/Components")

local Notifications = {}
local MAX_VISIBLE = 3
local FADE_IN, FADE_OUT = 0.18, 0.22
local DEFAULT_DURATION = 4

function Notifications.new(gui, scope, theme, options)
	theme = theme or C.Theme
	options = options or {}
	local top = options.Placement == "Top"
	local TweenService = game:GetService("TweenService")
	local notifier = {}
	local sequence = 0
	local handles = {}

	local function logWarning(message)
		if options.Log then
			options.Log:Warn("%s", message)
		else
			warn("[Jkrouzt][Notifications] " .. message)
		end
	end

	-- Toasts get their own top-most ScreenGui: a renderer's workspace (and the console) can never cover
	-- them, and they keep working while a renderer's workspace gui is disabled.
	local layer = gui
	do
		local okLayer, created = pcall(function()
			local host = gui:IsA("ScreenGui") and gui.Parent or nil
			if not host then return nil end
			local top = 0
			for _, sibling in ipairs(host:GetChildren()) do
				if sibling:IsA("ScreenGui") and sibling.Name ~= "JkrouztToasts" and sibling.Name ~= "JkrouztIntro" and sibling.Name ~= "JkrouztStyleChooser" then
					top = math.max(top, sibling.DisplayOrder)
				end
			end
			local toastGui = Instance.new("ScreenGui")
			toastGui.Name = "JkrouztToasts"
			toastGui.ResetOnSpawn = false
			toastGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
			toastGui.IgnoreGuiInset = gui.IgnoreGuiInset
			pcall(function() toastGui.ScreenInsets = gui.ScreenInsets end)
			toastGui.DisplayOrder = math.max(top + 10, 10050) -- above the Admin bar (10000) so a toast is never hidden by it
			toastGui.Parent = host
			return toastGui
		end)
		if okLayer and created then
			layer = scope:Instance(created)
		end
	end

	local container = scope:Instance(C.New("Frame", {
		Name = "Notifications",
		AnchorPoint = top and Vector2.new(0.5, 0) or Vector2.new(1, 1),
		Position = top and UDim2.new(0.5, 0, 0, 10) or UDim2.new(1, -10, 1, -10),
		Size = top and UDim2.new(1, -24, 0, 286) or UDim2.new(0, 300, 0, 286),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 200,
		Parent = layer,
	}, {
		C.New("UISizeConstraint", { MaxSize = Vector2.new(300, math.huge) }),
		C.New("UIListLayout", {
			Padding = UDim.new(0, 6),
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = top and Enum.VerticalAlignment.Top or Enum.VerticalAlignment.Bottom,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	}))

	local palette = {
		Info = theme.Accent,
		Success = theme.Success,
		Warn = theme.Warning or Color3.fromRGB(210, 150, 0),
		Error = theme.Danger,
	}

	-- ASCII fallbacks only: Success/Error badges and the close button are drawn natively (UI/Icon) when it is available.
	local GLYPHS = { Info = "i", Success = "+", Warn = "!", Error = "x" }
	local function normalizeLevel(level)
		level = tostring(level or "Info")
		if level == "Warning" then level = "Warn" end
		if level == "Danger" then level = "Error" end
		if not palette[level] then level = "Info" end
		return level
	end

	local function accentFor(level)
		return palette[normalizeLevel(level)] or palette.Info
	end

	local function cancelThread(handle, field)
		local thread = handle[field]
		if thread then
			pcall(task.cancel, thread)
			handle[field] = nil
		end
	end

	local function captureBaseTransparency(root)
		local function capture(object)
			if not object:IsA("GuiObject") then
				if object:IsA("UIStroke") and object:GetAttribute("JkToastBaseStroke") == nil then
					object:SetAttribute("JkToastBaseStroke", object.Transparency)
				end
				return
			end
			if object:GetAttribute("JkToastBaseBackground") == nil then
				object:SetAttribute("JkToastBaseBackground", object.BackgroundTransparency)
			end
			if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
				if object:GetAttribute("JkToastBaseText") == nil then
					object:SetAttribute("JkToastBaseText", object.TextTransparency)
				end
			end
			if object:IsA("ImageLabel") or object:IsA("ImageButton") then
				if object:GetAttribute("JkToastBaseImage") == nil then
					object:SetAttribute("JkToastBaseImage", object.ImageTransparency)
				end
			end
		end
		capture(root)
		for _, object in ipairs(root:GetDescendants()) do capture(object) end
	end

	local function fade(handle, visible, duration)
		local toast = handle.Instance
		if not toast or not toast.Parent then return end
		for _, running in ipairs(handle._animations) do
			pcall(function() running:Cancel() end)
		end
		table.clear(handle._animations)
		captureBaseTransparency(toast)
		local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		local function play(object, properties)
			if duration <= 0 then
				pcall(function()
					for property, value in pairs(properties) do object[property] = value end
				end)
				return nil
			end
			local ok, animation = pcall(function() return TweenService:Create(object, info, properties) end)
			if ok and animation then
				table.insert(handle._animations, animation)
				animation:Play()
				return animation
			end
			return nil
		end
		local function apply(object)
			if object:IsA("GuiObject") then
				local bg = object:GetAttribute("JkToastBaseBackground")
				if bg ~= nil then play(object, { BackgroundTransparency = visible and bg or 1 }) end
				if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
					local alpha = object:GetAttribute("JkToastBaseText")
					if alpha ~= nil then play(object, { TextTransparency = visible and alpha or 1 }) end
				end
				if object:IsA("ImageLabel") or object:IsA("ImageButton") then
					local alpha = object:GetAttribute("JkToastBaseImage")
					if alpha ~= nil then play(object, { ImageTransparency = visible and alpha or 1 }) end
				end
			elseif object:IsA("UIStroke") then
				local alpha = object:GetAttribute("JkToastBaseStroke")
				if alpha ~= nil then play(object, { Transparency = visible and alpha or 1 }) end
			end
		end
		apply(toast)
		for _, object in ipairs(toast:GetDescendants()) do apply(object) end
	end

	local function forgetHandle(handle)
		for i = #handles, 1, -1 do
			if handles[i] == handle then
				table.remove(handles, i)
				return
			end
		end
	end

	local function cleanupHandle(handle)
		cancelThread(handle, "_lifeThread")
		cancelThread(handle, "_dismissThread")
		if handle._actionConnection then
			handle._actionConnection:Disconnect()
			handle._actionConnection = nil
		end
		if handle._suppressConnection then
			handle._suppressConnection:Disconnect()
			handle._suppressConnection = nil
		end
		for _, field in ipairs({ "_closeConnection", "_moreConnection" }) do
			if handle[field] then handle[field]:Disconnect(); handle[field] = nil end
		end
		for _, animation in ipairs(handle._animations) do
			pcall(function() animation:Cancel() end)
		end
		table.clear(handle._animations)
		if handle._progressTween then
			pcall(function() handle._progressTween:Cancel() end)
			handle._progressTween = nil
		end
		if handle._expiryTween then pcall(function() handle._expiryTween:Cancel() end); handle._expiryTween = nil end
	end

	-- One cleanup callback owns active notifications. Avoid retaining one cleanup closure per toast.
	scope:OnCleanup(function()
		for i = #handles, 1, -1 do
			local handle = handles[i]
			handle._dismissed = true
			handle._leaving = true
			cleanupHandle(handle)
			if handle.Instance and handle.Instance.Parent then handle.Instance:Destroy() end
		end
		table.clear(handles)
	end)

	local function dismiss(handle)
		if handle._dismissed or handle._leaving then return false end
		handle._leaving = true
		if handle.Instance then handle.Instance:SetAttribute("Leaving", true) end
		cancelThread(handle, "_lifeThread")
		if handle._actionConnection then
			handle._actionConnection:Disconnect()
			handle._actionConnection = nil
		end
		if handle._suppressConnection then
			handle._suppressConnection:Disconnect()
			handle._suppressConnection = nil
		end
		handle._animationId += 1
		local animationId = handle._animationId
		fade(handle, false, FADE_OUT)
		handle._dismissThread = task.delay(FADE_OUT + 0.04, function()
			if handle._animationId ~= animationId or handle._dismissed then return end
			handle._dismissed = true
			handle._dismissThread = nil -- this callback is the active timer; do not cancel itself
			cleanupHandle(handle)
			if handle.Instance and handle.Instance.Parent then handle.Instance:Destroy() end
			forgetHandle(handle)
		end)
		return true
	end

	local function scheduleExpiry(handle, duration)
		cancelThread(handle, "_lifeThread")
		if type(duration) ~= "number" then duration = DEFAULT_DURATION end
		if duration <= 0 then return end
		handle._lifeThread = task.delay(duration, function()
			handle._lifeThread = nil
			dismiss(handle)
		end)
	end

	local function createProgress(handle, value)
		local toast = handle.Instance
		if not toast or not toast.Parent then return end
		local track = toast:FindFirstChild("ProgressTrack")
		if value == false or value == nil then
			if track then track.Visible = false end
			handle._progressFill = nil
			return
		end
		if not track then
			track = C.New("Frame", {
				Name = "ProgressTrack",
				Position = UDim2.new(0, 14, 1, -4),
				Size = UDim2.new(1, -28, 0, 2),
				BackgroundColor3 = theme.BorderSoft or theme.Border,
				BackgroundTransparency = 0.18,
				BorderSizePixel = 0,
				ZIndex = 203,
				Parent = toast,
			}, { C.Corner(99) })
			local fill = C.New("Frame", {
				Name = "ProgressFill",
				Size = UDim2.new(0, 0, 1, 0),
				BackgroundColor3 = handle.Accent,
				BorderSizePixel = 0,
				ZIndex = 204,
				Parent = track,
			}, { C.Corner(99) })
			handle._progressFill = fill
		else
			handle._progressFill = track:FindFirstChild("ProgressFill")
			track.Visible = true
		end
		if handle._progressFill then
			local progress = math.clamp(tonumber(value) or 0, 0, 1)
			if handle._progressTween then pcall(function() handle._progressTween:Cancel() end) end
			handle._progressTween = TweenService:Create(handle._progressFill, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.new(progress, 0, 1, 0) })
		handle._progressTween:Play()
		end
		captureBaseTransparency(toast)
	end

	local function updateAction(handle, actionText, onAction)
		local toast = handle.Instance
		if not toast then return end
		local button = toast:FindFirstChild("ToastAction")
		if actionText == false or actionText == "" or type(onAction) ~= "function" then
			if handle._actionConnection then
				handle._actionConnection:Disconnect()
				handle._actionConnection = nil
			end
			if button then button:Destroy() end
			return
		end
		if not button then
			button = C.New("TextButton", {
				Name = "ToastAction",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 12, 1, -7),
				Size = UDim2.new(0, 76, 0, 22),
				BackgroundColor3 = handle.Accent,
				BackgroundTransparency = 0.12,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Active = true,
				Selectable = false,
				Font = C.Font.Bold,
				TextSize = 9,
				TextColor3 = Color3.fromRGB(255, 255, 255),
				Text = tostring(actionText),
				ZIndex = 204,
				Parent = toast,
			}, { C.Corner(6), C.Stroke(handle.Accent, 0.42, 1) })
		else
			button.Text = tostring(actionText)
			button.BackgroundColor3 = handle.Accent
		end
		if handle._actionConnection then
			handle._actionConnection:Disconnect()
			handle._actionConnection = nil
		end
		handle._actionConnection = button.Activated:Connect(function()
			if handle._dismissed or handle._leaving then return end
			local callback = handle._options.OnAction
			if type(callback) == "function" then
				local ok, err = pcall(callback, handle)
				if not ok then logWarning("action failed: " .. tostring(err)) end
			end
			dismiss(handle)
		end)
		captureBaseTransparency(toast)
	end

	local function updateSuppress(handle)
		local toast = handle.Instance
		if not toast then return end
		local key = handle._options.NotificationKey
		local severityAllows = handle.Level == "Info" or handle.Level == "Success"
		local enabled = severityAllows and handle._options.Critical ~= true and handle._options.CanSuppress == true
			and type(key) == "string" and key ~= ""
			and type(handle._options.OnSuppress) == "function"
		local button = toast:FindFirstChild("ToastSuppress")
		if not enabled then
			if handle._suppressConnection then handle._suppressConnection:Disconnect(); handle._suppressConnection = nil end
			if button then button:Destroy() end
			return
		end
		local hasAction = type(handle._options.ActionText) == "string" and handle._options.ActionText ~= "" and type(handle._options.OnAction) == "function"
		local left = hasAction and 94 or 12
		local availableWidth = math.max(40, (toast.AbsoluteSize.X > 0 and toast.AbsoluteSize.X or 300) - left - 82)
		local buttonWidth = math.clamp(availableWidth, 40, 100)
		local buttonText = buttonWidth < 78 and "Mute" or "Never show again"
		if not button then
			button = C.New("TextButton", {
				Name = "ToastSuppress", AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, left, 1, -7),
				Size = UDim2.fromOffset(buttonWidth, 22), BackgroundTransparency = 1, BorderSizePixel = 0,
				AutoButtonColor = false, Active = true, Selectable = false,
				Font = C.Font.Bold, TextSize = 8, TextColor3 = handle.Accent,
				Text = buttonText, TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 204, Parent = toast,
			})
		else
			button.Position = UDim2.new(0, left, 1, -7)
			button.Size = UDim2.fromOffset(buttonWidth, 22)
			button.Text = buttonText
			button.TextColor3 = handle.Accent
		end
		if handle._suppressConnection then handle._suppressConnection:Disconnect(); handle._suppressConnection = nil end
		handle._suppressConnection = button.Activated:Connect(function()
			if handle._dismissed or handle._leaving then return end
			local ok, result = pcall(handle._options.OnSuppress, key, handle)
			if not ok then
				logWarning("notification suppression failed: " .. tostring(result))
				return
			end
			if result == false then return end
			dismiss(handle)
		end)
		captureBaseTransparency(toast)
	end

	local function updateLevel(handle, level)
		handle.Level = normalizeLevel(level)
		handle.Accent = accentFor(handle.Level)
		local toast = handle.Instance
		local stroke = toast and toast:FindFirstChildOfClass("UIStroke")
		local rail = toast and toast:FindFirstChild("Rail")
		if stroke then stroke.Color = handle.Accent end
		if rail then rail.BackgroundColor3 = handle.Accent end
		local suppress = toast and toast:FindFirstChild("ToastSuppress")
		if suppress then suppress.TextColor3 = handle.Accent end
		local action = toast and toast:FindFirstChild("ToastAction")
		if action then
			action.BackgroundColor3 = handle.Accent
			local actionStroke = action:FindFirstChildOfClass("UIStroke")
			if actionStroke then actionStroke.Color = handle.Accent end
		end
		local fill = handle._progressFill
		if fill then fill.BackgroundColor3 = handle.Accent end
	end

	local function setBodyHeight(handle)
		local toast = handle.Instance
		if not toast then return end
		local hasAction = type(handle._options.ActionText) == "string" and handle._options.ActionText ~= "" and type(handle._options.OnAction) == "function"
		local hasSuppress = (handle.Level == "Info" or handle.Level == "Success") and handle._options.Critical ~= true
			and handle._options.CanSuppress == true and type(handle._options.OnSuppress) == "function"
		local hasProgress = type(handle._options.Progress) == "number"
		local height = 80 + ((hasAction or hasSuppress) and 8 or 0) + (hasProgress and 4 or 0)
		handle._baseHeight = height
		toast.Size = UDim2.new(1, 0, 0, handle._expanded and (height + 46) or height)
	end

	-- "View more" is only offered when the text really is cut off.
	local TextService = game:GetService("TextService")
	local function refreshMore(handle)
		local more, body = handle.MoreButton, handle.TextLabel
		if not more or not body then return end
		local needed = true
		pcall(function()
			local width = math.max(60, (handle.Instance.AbsoluteSize.X > 0 and handle.Instance.AbsoluteSize.X or 280) - 52)
			local size = TextService:GetTextSize(body.Text, body.TextSize, body.Font, Vector2.new(width, 10000))
			needed = size.Y > 28
		end)
		more.Visible = needed or handle._expanded == true
	end

	local function makeHandle(title, text, level, duration, pushOptions)
		if type(pushOptions) ~= "table" then pushOptions = {} end
		sequence += 1
		local accent = accentFor(level)
		local toast = C.New("Frame", {
			Name = "Toast",
			Size = UDim2.new(1, 0, 0, 72),
			BackgroundColor3 = theme.Surface,
			BackgroundTransparency = 0.04,
			BorderSizePixel = 0,
			LayoutOrder = top and -sequence or sequence,
			Active = false,
			ZIndex = 201,
			Parent = container,
		}, { C.Corner(10), C.Stroke(accent, 0.36, 1) })
		toast:SetAttribute("Seq", sequence)
		local rail = C.New("Frame", {
			Name = "Rail",
			Size = UDim2.new(0, 3, 0, 26),
			Position = UDim2.new(0, 0, 0.5, -13),
			BackgroundColor3 = accent,
			BorderSizePixel = 0,
			ZIndex = 202,
			Parent = toast,
		}, { C.Corner(99) })
		-- Severity is carried by a glyph as well as colour (i / check / ! / x).
		local badge = C.New("Frame", {
			Name = "Badge",
			Position = UDim2.fromOffset(12, 8),
			Size = UDim2.fromOffset(20, 20),
			BackgroundColor3 = accent,
			BackgroundTransparency = 0.78,
			BorderSizePixel = 0,
			ZIndex = 202,
			Parent = toast,
		}, { C.Corner(99) })
		local glyph = C.Label({
			Name = "Glyph",
			Text = GLYPHS[normalizeLevel(level)],
			TextColor3 = accent,
			Font = C.Font.Bold,
			TextSize = 12,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 203,
			Parent = badge,
		})
		glyph.TextXAlignment = Enum.TextXAlignment.Center
		local nativeKind = ({ Success = "check", Error = "close" })[normalizeLevel(level)]
		if nativeKind and C.CreateIcon then
			glyph.Text = ""
			C.CreateIcon(badge, { Name = "GlyphIcon", Kind = nativeKind, Size = 12, Color = accent, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 203 })
		end
		local titleLabel = C.Label({
			Name = "Title",
			Text = tostring(title or "Notification"),
			TextColor3 = theme.Text,
			Font = C.Font.Bold,
			TextSize = 13,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, -72, 0, 20),
			Position = UDim2.fromOffset(40, 8),
			ZIndex = 202,
			Parent = toast,
		})
		local bodyLabel = C.Label({
			Name = "Description",
			Text = tostring(text or ""),
			Font = C.Font.Regular,
			TextSize = 11,
			TextColor3 = theme.Text,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, -52, 0, 26),
			Position = UDim2.fromOffset(40, 28),
			ZIndex = 202,
			Parent = toast,
		})
		local handle = {
			Instance = toast,
			TitleLabel = titleLabel,
			TextLabel = bodyLabel,
			Level = normalizeLevel(level),
			Accent = accent,
			BadgeFrame = badge,
			GlyphLabel = glyph,
			_options = pushOptions or {},
			_animationId = 0,
			_animations = {},
			_dismissed = false,
			_leaving = false,
		}

		function handle:Dismiss()
			return dismiss(self)
		end
		local closeButton = C.New("TextButton", { Name = "ToastClose", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 5), Size = UDim2.fromOffset(20, 20), BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Active = true, Selectable = false, Font = C.Font.Bold, Text = "×", TextSize = 16, TextColor3 = theme.Muted, ZIndex = 205, Parent = toast })
		-- Native-drawn close mark: no asset file, no font glyph, and it follows the theme.
		if C.CreateIcon then
			closeButton.Text = ""
			C.CreateIcon(closeButton, { Name = "ToastCloseIcon", Kind = "close", Size = 12, Color = C.Theme.Muted, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = closeButton.ZIndex + 1 })
		end
		handle._closeConnection = closeButton.Activated:Connect(function() dismiss(handle) end)
		local moreButton = C.New("TextButton", { Name = "ToastMore", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -10, 1, -7), Size = UDim2.fromOffset(72, 18), BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Active = true, Selectable = false, Font = C.Font.Bold, Text = "View more", TextSize = 9, TextColor3 = handle.Accent, ZIndex = 205, Parent = toast })
		handle._expanded = false
		handle._moreConnection = moreButton.Activated:Connect(function()
			if handle._dismissed or handle._leaving then return end
			handle._expanded = not handle._expanded
			bodyLabel.TextTruncate = handle._expanded and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd
			bodyLabel.Size = handle._expanded and UDim2.new(1, -52, 0, 72) or UDim2.new(1, -52, 0, 26)
			moreButton.Text = handle._expanded and "Show less" or "View more"
			setBodyHeight(handle)
		end)
		handle.MoreButton = moreButton
		function handle:Update(values)
			if self._dismissed or self._leaving or type(values) ~= "table" then return false end
			if values.Title ~= nil then self.TitleLabel.Text = tostring(values.Title) end
			if values.Text ~= nil then self.TextLabel.Text = tostring(values.Text) end
			if values.Description ~= nil then self.TextLabel.Text = tostring(values.Description) end
			if values.Text ~= nil or values.Description ~= nil then refreshMore(self) end
			if values.Level ~= nil then updateLevel(self, values.Level) end
			if values.ActionText ~= nil then self._options.ActionText = values.ActionText end
			if values.OnAction ~= nil then self._options.OnAction = values.OnAction end
			if values.Progress ~= nil then self._options.Progress = values.Progress end
			if values.CanSuppress ~= nil then self._options.CanSuppress = values.CanSuppress end
			if values.NotificationKey ~= nil then self._options.NotificationKey = values.NotificationKey end
			if values.OnSuppress ~= nil then self._options.OnSuppress = values.OnSuppress end
			if values.Critical ~= nil then self._options.Critical = values.Critical end
			if values.ActionText ~= nil or values.OnAction ~= nil then
				updateAction(self, self._options.ActionText, self._options.OnAction)
			end
			if values.Level ~= nil or values.CanSuppress ~= nil or values.NotificationKey ~= nil or values.OnSuppress ~= nil or values.Critical ~= nil or values.ActionText ~= nil or values.OnAction ~= nil then
				updateSuppress(self)
			end
			if values.Progress ~= nil then createProgress(self, self._options.Progress) end
			if values.Duration ~= nil then scheduleExpiry(self, values.Duration) end
			setBodyHeight(self)
			captureBaseTransparency(self.Instance)
			return true
		end
		function handle:SetProgress(value)
			return self:Update({ Progress = value })
		end
		function handle:SetText(newText)
			return self:Update({ Text = newText })
		end
		table.insert(handles, handle)

		updateAction(handle, handle._options.ActionText, handle._options.OnAction)
		updateSuppress(handle)
		if type(handle._options.Progress) == "number" then createProgress(handle, handle._options.Progress) end
		setBodyHeight(handle)
		refreshMore(handle)
		captureBaseTransparency(toast)
		-- Start fully transparent; fade() stores and reuses each object's intended opacity.
		fade(handle, false, 0)
		-- nil means "use the default"; the expiry indicator must match the real lifetime.
		local lifeDuration = type(duration) == "number" and duration or DEFAULT_DURATION
		scheduleExpiry(handle, lifeDuration)
		if type(lifeDuration) == "number" and lifeDuration > 0 then
			local expiryTrack = C.New("Frame", { Name = "ExpiryTrack", Position = UDim2.new(0, 0, 1, -2), Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = handle.Accent, BackgroundTransparency = 0.72, BorderSizePixel = 0, ZIndex = 204, Parent = toast }, { C.Corner(99) })
			local expiryFill = C.New("Frame", { Name = "ExpiryFill", Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = handle.Accent, BorderSizePixel = 0, ZIndex = 205, Parent = expiryTrack }, { C.Corner(99) })
			handle._expiryTween = TweenService:Create(expiryFill, TweenInfo.new(lifeDuration, Enum.EasingStyle.Linear), { Size = UDim2.new(0, 0, 1, 0) })
			handle._expiryTween:Play()
		end
		handle._animationId += 1
		local animationId = handle._animationId
		task.defer(function()
			if handle._dismissed or handle._leaving or handle._animationId ~= animationId or not toast.Parent then return end
			fade(handle, true, FADE_IN)
		end)
		return handle
	end

	local function notificationKey(value, title)
		local source = type(value) == "string" and value or title
		local raw = tostring(source or "notification"):lower()
		raw = raw:gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
		if raw == "" then raw = "notification" end
		if #raw > 48 then raw = raw:sub(1, 48) end
		if raw:sub(1, 9) == "category_" then return raw end
		return "category_" .. raw
	end

	function notifier:Push(title, text, level, duration, pushOptions)
		local normalized = normalizeLevel(level)
		local configured = type(pushOptions) == "table" and table.clone(pushOptions) or {}
		local key = notificationKey(configured.NotificationKey, title)
		local severityAllows = normalized == "Info" or normalized == "Success"
		local canSuppress = severityAllows and configured.Critical ~= true and configured.CanSuppress ~= false and type(options.OnSuppress) == "function"
		if canSuppress and type(options.IsSuppressed) == "function" then
			local okSuppressed, suppressed = pcall(options.IsSuppressed, key)
			if okSuppressed and suppressed == true then return nil end
		end
		if canSuppress then
			configured.NotificationKey = key
			configured.CanSuppress = true
			configured.OnSuppress = function() return options.OnSuppress(key, tostring(title or "Notification")) end
		else
			configured.CanSuppress = false
			configured.OnSuppress = nil
		end
		pushOptions = configured
		for i = #handles, 1, -1 do
			local existing = handles[i]
			if existing._dismissed or not existing.Instance or not existing.Instance.Parent then
				table.remove(handles, i)
			end
		end
		local live = {}
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Frame") and child.Name == "Toast" and not child:GetAttribute("Leaving") then
				live[#live + 1] = child
			end
		end
		table.sort(live, function(a, b)
				return (a:GetAttribute("Seq") or 0) < (b:GetAttribute("Seq") or 0)
			end)
		while #live >= MAX_VISIBLE do
			local oldest = table.remove(live, 1)
			for _, handle in ipairs(handles) do
				if handle.Instance == oldest then dismiss(handle); break end
			end
		end
		return makeHandle(title, text, level, duration, pushOptions)
	end

	function notifier:Dismiss(handle)
		if handle and type(handle.Dismiss) == "function" then return handle:Dismiss() end
		return false
	end
	function notifier:Update(handle, values)
		if handle and type(handle.Update) == "function" then return handle:Update(values) end
		return false
	end
	function notifier:Clear()
		for _, handle in ipairs(handles) do dismiss(handle) end
	end

	return notifier
end

return Notifications
