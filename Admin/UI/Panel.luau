-- Admin/UI/Panel: two optional floating presentations backed by one CommandBarModel and Admin engine.
-- cmdbar opens the full bar; cmdbar2 opens the draggable lite bar. Neither is shown at startup.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Effects = ctx.Require("UI/Effects")
local Result = ctx.Require("Admin/Result")
local CommandBarModel = ctx.Require("Admin/CommandBarModel")
local Panel = {}

local RESULT_LINES = 6
local RESULT_SECONDS = 8

function Panel.Mount(env, admin, scope)
	assert(type(admin) == "table" and type(admin.Execute) == "function", "Admin runtime is required")
	local jk = env.Jkrouzt
	local rendering = jk.Capabilities:Get("Rendering")
	local okParent, parent = rendering:Invoke("GetGuiParent")
	if not okParent or not parent then
		jk.Log:Warn("Admin.UI", "could not create command bars: %s", tostring(parent))
		return nil
	end
	local T = {
		Background = Color3.fromRGB(13, 14, 18), Surface = Color3.fromRGB(20, 22, 28),
		Surface2 = Color3.fromRGB(28, 31, 39), Border = Color3.fromRGB(63, 68, 82),
		Text = Color3.fromRGB(243, 245, 249), Muted = Color3.fromRGB(161, 168, 182),
		Accent = Color3.fromRGB(116, 159, 255), Success = Color3.fromRGB(104, 216, 150), Danger = Color3.fromRGB(238, 113, 118),
		Warning = Color3.fromRGB(240, 188, 96),
	}
	local function create(className, props, children) return Components.New(className, props, children) end
	local function connect(signal, callback)
		if scope and scope.Connect then scope:Connect(signal, callback) else signal:Connect(callback) end
	end
	local function onCleanup(fn)
		if scope and scope.OnCleanup then scope:OnCleanup(fn) end
	end
	local uis = jk.Services.UserInputService
	local touch = uis and uis.TouchEnabled == true
	local rowH = touch and 40 or 32
	local function reduced() return Effects.Reduced(jk) end
	local model = CommandBarModel.new(function() return jk.Admin end)

	local gui = create("ScreenGui", { Name = (jk.Config.UI.GuiName or "Jkrouzt") .. "AdminBar", ResetOnSpawn = false, IgnoreGuiInset = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 10000, Enabled = true })
	pcall(function() gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
	gui.Parent = parent
	onCleanup(function() if gui then gui:Destroy() end end)

	-- Full command bar. It is deliberately hidden on every fresh mount.
	local bar = create("Frame", { Name = "AdminCommandBar", Parent = gui, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -28), Size = UDim2.new(0.92, 0, 0, 52), BackgroundColor3 = T.Background, BorderSizePixel = 0, Visible = false, Active = true, ZIndex = 80 }, { Components.Corner(12), Components.Stroke(T.Accent, 0.25, 1), create("UISizeConstraint", { MinSize = Vector2.new(124, 36), MaxSize = Vector2.new(720, 52) }) })
	local inputStroke = Components.Stroke(T.Border, 0.5, 1)
	local input = create("TextBox", { Name = "CommandInput", Parent = bar, Position = UDim2.fromOffset(10, 8), Size = UDim2.new(1, -174, 0, 36), BackgroundColor3 = T.Surface, BorderSizePixel = 0, ClearTextOnFocus = false, PlaceholderText = admin.Prefix .. "help", Text = model:Prompt(), TextColor3 = T.Text, PlaceholderColor3 = T.Muted, Font = Components.Font.Regular, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 81 }, { Components.Corner(8), inputStroke, create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }) })
	local run = create("TextButton", { Parent = bar, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -96, 0, 8), Size = UDim2.fromOffset(54, 36), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Text = "RUN", TextColor3 = Color3.fromRGB(18, 16, 25), Font = Components.Font.Bold, TextSize = 11, ZIndex = 82 }, { Components.Corner(8) })
	local minimize = create("TextButton", { Name = "Minimize", Parent = bar, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -48, 0, 8), Size = UDim2.fromOffset(22, 36), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Text = "—", TextColor3 = T.Muted, Font = Components.Font.Bold, TextSize = 14, ZIndex = 82 }, { Components.Corner(7) })
	local close = create("TextButton", { Name = "Close", Parent = bar, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 8), Size = UDim2.fromOffset(32, 36), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Text = "×", TextColor3 = T.Muted, Font = Components.Font.Bold, TextSize = 17, ZIndex = 82 }, { Components.Corner(7) })
	local restore = create("TextButton", { Name = "Restore", Parent = bar, Position = UDim2.fromOffset(8, 5), Size = UDim2.fromOffset(76, 26), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Text = "CMD BAR", TextColor3 = T.Accent, Font = Components.Font.Bold, TextSize = 10, Visible = false, ZIndex = 82 }, { Components.Corner(7) })

	-- Lite bar: small, draggable, and independently closeable/minimizable.
	local miniBar = create("Frame", { Name = "AdminCommandBarLite", Parent = gui, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 54), Size = UDim2.fromOffset(touch and 300 or 340, 44), BackgroundColor3 = T.Background, BorderSizePixel = 0, Visible = false, Active = true, ZIndex = 100 }, { Components.Corner(11), Components.Stroke(T.Accent, 0.25, 1), create("UISizeConstraint", { MinSize = Vector2.new(124, 36), MaxSize = Vector2.new(420, 44) }) })
	local dragHandle = create("TextButton", { Name = "DragHandle", Parent = miniBar, Position = UDim2.fromOffset(5, 6), Size = UDim2.fromOffset(25, 32), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Text = "⠿", TextColor3 = T.Muted, Font = Components.Font.Bold, TextSize = 15, ZIndex = 101 }, { Components.Corner(7) })
	local miniInput = create("TextBox", { Name = "LiteCommandInput", Parent = miniBar, Position = UDim2.fromOffset(35, 6), Size = UDim2.new(1, -151, 0, 32), BackgroundColor3 = T.Surface, BorderSizePixel = 0, ClearTextOnFocus = false, PlaceholderText = model:Prefix() .. "command", Text = model:Prompt(), TextColor3 = T.Text, PlaceholderColor3 = T.Muted, Font = Components.Font.Regular, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 101 }, { Components.Corner(7), create("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }) })
	local miniRun = create("TextButton", { Parent = miniBar, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -78, 0, 6), Size = UDim2.fromOffset(40, 32), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Text = "↵", TextColor3 = Color3.fromRGB(18, 16, 25), Font = Components.Font.Bold, TextSize = 16, ZIndex = 102 }, { Components.Corner(7) })
	local miniMinimize = create("TextButton", { Name = "Minimize", Parent = miniBar, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -47, 0, 6), Size = UDim2.fromOffset(25, 32), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Text = "—", TextColor3 = T.Muted, Font = Components.Font.Bold, TextSize = 13, ZIndex = 102 }, { Components.Corner(7) })
	local miniClose = create("TextButton", { Name = "Close", Parent = miniBar, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 6), Size = UDim2.fromOffset(35, 32), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Text = "×", TextColor3 = T.Muted, Font = Components.Font.Bold, TextSize = 16, ZIndex = 102 }, { Components.Corner(7) })
	local miniRestore = create("TextButton", { Name = "RestoreLite", Parent = miniBar, Position = UDim2.fromOffset(6, 5), Size = UDim2.fromOffset(76, 26), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, Text = "CMD2  ▸", TextColor3 = T.Accent, Font = Components.Font.Bold, TextSize = 10, Visible = false, ZIndex = 102 }, { Components.Corner(7) })

	local glow = Effects.FocusGlow(input, scope, { Stroke = inputStroke, StrokeRest = 0.5, StrokeActive = 0.15, Pad = 14, Rest = 1, Active = 0.55, Reduced = reduced })

	local feedback = create("Frame", { Name = "AdminFeedback", Parent = gui, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -86), Size = UDim2.new(0.92, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T.Background, BorderSizePixel = 0, Visible = false, ZIndex = 80 }, { Components.Corner(10), Components.Stroke(T.Border, 0.5, 1), create("UISizeConstraint", { MinSize = Vector2.new(280, 0), MaxSize = Vector2.new(720, 10000) }), create("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }), create("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }) })
	local feedbackStroke = feedback:FindFirstChildOfClass("UIStroke")
	local lastResult, hideThread
	local cancelPulse = function() end
	local function clearFeedback()
		for _, child in ipairs(feedback:GetChildren()) do
			if child:IsA("GuiObject") then child:Destroy() end
		end
	end
	local function cancelHide()
		if hideThread then pcall(task.cancel, hideThread) end
		hideThread = nil
	end
	onCleanup(function() cancelHide(); cancelPulse() end)

	-- Feedback panel above the full bar: suggestions while typing, otherwise the latest result.
	local LEVEL_COLOR = { success = T.Success, info = T.Text, error = T.Danger }
	local function truncateLines(message)
		local lines, count = {}, 0
		for line in (message .. "\n"):gmatch("(.-)\n") do
			count += 1
			if count <= RESULT_LINES then lines[#lines + 1] = line end
		end
		if count > RESULT_LINES then lines[#lines + 1] = "… +" .. (count - RESULT_LINES) .. " more lines (see Admin in the Hub)" end
		return table.concat(lines, "\n")
	end

	local function render()
		clearFeedback()
		if not bar.Visible or bar:GetAttribute("Minimized") == true then feedback.Visible = false return end
		local text = input.Text
		local shown = false
		if not model:IsPromptOnly(text) then
			local limit = touch and 4 or 5
			local order = 0
			for _, suggestion in ipairs(model:Suggestions(text, limit)) do
				order += 1
				shown = true
				if suggestion.Insert then
					local insert = suggestion.Insert
					local row = create("TextButton", { Name = "Suggestion", Parent = feedback, Size = UDim2.new(1, 0, 0, rowH), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, LayoutOrder = order, Text = "", AutoButtonColor = true, ZIndex = 81 }, { Components.Corner(7) })
					local titleText = suggestion.Label .. (suggestion.Alias and ("  (" .. suggestion.Alias .. ")") or "")
					Components.Label({ Parent = row, Text = titleText, Position = UDim2.fromOffset(8, 0), Size = UDim2.new(0.34, -8, 1, 0), Font = Components.Font.Bold, TextSize = 11, TextColor3 = T.Text, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 82 })
					Components.Label({ Parent = row, Text = suggestion.Description, Position = UDim2.new(0.34, 0, 0, 0), Size = UDim2.new(0.66, -8, 1, 0), TextSize = 10, TextColor3 = T.Muted, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 82 })
					connect(row.Activated, function()
						input.Text = model:EnsurePrefix(insert)
						input.CursorPosition = #input.Text + 1
						input:CaptureFocus()
					end)
				else
					create("TextLabel", { Name = "ArgumentHint", Parent = feedback, Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, LayoutOrder = order, Text = suggestion.Usage .. "   ·   " .. suggestion.Label, TextColor3 = T.Muted, Font = Components.Font.Regular, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 81 })
				end
			end
		elseif lastResult then
			shown = true
			local level = Result.Level(lastResult)
			create("TextLabel", { Name = "ResultText", Parent = feedback, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Text = Result.Glyph(lastResult) .. "  " .. truncateLines(tostring(lastResult.Message or "")), TextColor3 = LEVEL_COLOR[level], Font = Components.Font.Regular, TextSize = 12, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 81 })
		end
		feedback.Visible = shown
	end

	local function paintInput(textBox)
		local color = T.Border
		if not model:IsPromptOnly(textBox.Text) then
			local check = model:Validate(textBox.Text)
			if check.Level == "error" then color = T.Danger elseif check.Level == "warning" then color = T.Warning end
		end
		if textBox == input then inputStroke.Color = color end
	end

	local fullMinimized, liteMinimized = false, false
	local function setFullMinimized(value)
		fullMinimized = value == true
		bar:SetAttribute("Minimized", fullMinimized)
		bar.Size = fullMinimized and UDim2.fromOffset(124, 36) or UDim2.new(0.92, 0, 0, 52)
		input.Visible, run.Visible, minimize.Visible = not fullMinimized, not fullMinimized, not fullMinimized
		restore.Visible = fullMinimized
		close.Position = UDim2.new(1, -8, 0, fullMinimized and 5 or 8)
		close.Size = UDim2.fromOffset(32, fullMinimized and 26 or 36)
		render()
	end
	local function setLiteMinimized(value)
		liteMinimized = value == true
		miniBar:SetAttribute("Minimized", liteMinimized)
		miniBar.Size = liteMinimized and UDim2.fromOffset(124, 36) or UDim2.fromOffset(touch and 300 or 340, 44)
		dragHandle.Visible, miniInput.Visible, miniRun.Visible, miniMinimize.Visible = not liteMinimized, not liteMinimized, not liteMinimized, not liteMinimized
		miniRestore.Visible = liteMinimized
		miniClose.Position = UDim2.new(1, -6, 0, liteMinimized and 5 or 6)
		miniClose.Size = UDim2.fromOffset(35, liteMinimized and 26 or 32)
	end

	local function setFullOpen(value)
		value = value == true
		if value then
			miniBar.Visible = false
			pcall(function() miniInput:ReleaseFocus() end)
		end
		bar.Visible = value
		if value then
			setFullMinimized(false)
			input.PlaceholderText = model:Prefix() .. "help"
			if input.Text == "" then input.Text = model:EnsurePrefix(input.Text) end
			input.CursorPosition = #input.Text + 1
			input:CaptureFocus()
		else
			pcall(function() input:ReleaseFocus() end)
			glow.Set(false)
			model:Reset()
			lastResult = nil
			cancelHide()
		end
		render()
	end
	local function setLiteOpen(value)
		value = value == true
		if value then
			setFullOpen(false)
			feedback.Visible = false
		end
		miniBar.Visible = value
		if value then
			setLiteMinimized(false)
			miniInput.Text = model:Prompt()
			miniInput:CaptureFocus()
		else
			pcall(function() miniInput:ReleaseFocus() end)
			model:Reset()
		end
	end

	local function showResult(result)
		if bar.Visible then
			lastResult = result
			cancelPulse()
			if feedbackStroke then
				cancelPulse = Effects.PulseStroke(feedbackStroke, ({ success = T.Success, info = T.Accent, error = T.Danger })[Result.Level(result)], 0.5, reduced())
			end
			cancelHide()
			hideThread = task.delay(RESULT_SECONDS, function()
				hideThread = nil
				lastResult = nil
				if gui and gui.Parent then render() end
			end)
			render()
		elseif jk.UI and type(jk.UI.Notify) == "function" and tostring(result.Message or "") ~= "" then
			local level = result.Ok and (result.Kind == "Success" and "Success" or "Info") or "Error"
			pcall(jk.UI.Notify, jk.UI, "Jkrouzt Admin", tostring(result.Message), level, 5)
		end
	end

	local function execute(textBox, returnFocus)
		local text = textBox.Text
		if model:IsPromptOnly(text) then return end
		local normalized = model:EnsurePrefix(text)
		local _, failure = model:Submit(normalized)
		if failure then showResult(Result.Error(failure, "SUBMIT_FAILED")) end
		textBox.Text = model:Prompt()
		textBox.CursorPosition = #textBox.Text + 1
		if returnFocus then textBox:CaptureFocus() end
	end
	local function bindInput(textBox, isFull)
		connect(textBox.FocusLost, function(enterPressed)
			if isFull then glow.Set(false) end
			if enterPressed then execute(textBox, (isFull and bar.Visible and not fullMinimized) or (not isFull and miniBar.Visible and not liteMinimized)) end
		end)
		connect(textBox.Focused, function() if isFull then glow.Set(true) end end)
		connect(textBox:GetPropertyChangedSignal("Text"), function()
			if textBox.Text:find("[\t\r\n]") then textBox.Text = (textBox.Text:gsub("[\t\r\n]", "")); return end
			model:OnTextChanged(textBox.Text)
			if not model:IsPromptOnly(textBox.Text) then lastResult = nil end
			paintInput(textBox)
			if isFull then render() end
		end)
		connect(textBox.InputBegan, function(inputObject)
			local key = inputObject.KeyCode
			if key == Enum.KeyCode.Up then
				local previous = model:Previous(textBox.Text)
				if previous then textBox.Text = model:EnsurePrefix(previous); textBox.CursorPosition = #textBox.Text + 1 end
			elseif key == Enum.KeyCode.Down then
				local nextText = model:Next()
				if nextText then textBox.Text = model:EnsurePrefix(nextText); textBox.CursorPosition = #textBox.Text + 1 end
			elseif key == Enum.KeyCode.Tab then
				local completed = model:Complete(textBox.Text)
				if completed then textBox.Text = model:EnsurePrefix(completed); textBox.CursorPosition = #textBox.Text + 1 end
			end
		end)
	end
	bindInput(input, true)
	bindInput(miniInput, false)
	connect(run.Activated, function() execute(input, bar.Visible and not fullMinimized) end)
	connect(miniRun.Activated, function() execute(miniInput, miniBar.Visible and not liteMinimized) end)
	connect(minimize.Activated, function() setFullMinimized(true) end)
	connect(restore.Activated, function()
		setFullMinimized(false)
		input:CaptureFocus()
	end)
	connect(close.Activated, function() setFullOpen(false) end)
	connect(miniMinimize.Activated, function() setLiteMinimized(true) end)
	connect(miniRestore.Activated, function()
		setLiteMinimized(false)
		miniInput:CaptureFocus()
	end)
	connect(miniClose.Activated, function() setLiteOpen(false) end)

	-- Drag the lite bar by its grip; input changes are scoped and stop when the pointer/touch ends.
	if uis then
		local dragging, dragStart, startPosition, dragInput = false, nil, nil, nil
		connect(dragHandle.InputBegan, function(inputObject)
			if inputObject.UserInputType == Enum.UserInputType.MouseButton1 or inputObject.UserInputType == Enum.UserInputType.Touch then
				dragging = true
				dragStart = inputObject.Position
				startPosition = miniBar.Position
				connect(inputObject.Changed, function()
					if inputObject.UserInputState == Enum.UserInputState.End then dragging = false end
				end)
			end
		end)
		connect(dragHandle.InputChanged, function(inputObject)
			if inputObject.UserInputType == Enum.UserInputType.MouseMovement or inputObject.UserInputType == Enum.UserInputType.Touch then dragInput = inputObject end
		end)
		connect(uis.InputChanged, function(inputObject)
			if dragging and (inputObject.UserInputType == Enum.UserInputType.MouseMovement or inputObject == dragInput) then
				local delta = inputObject.Position - dragStart
				miniBar.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
			end
		end)
		connect(uis.InputBegan, function(inputObject)
			if inputObject.KeyCode == Enum.KeyCode.Escape then
				if bar.Visible then setFullOpen(false) elseif miniBar.Visible then setLiteOpen(false) end
			end
		end)
	end

	local unsubscribe = admin.Engine:OnResult(showResult)
	onCleanup(unsubscribe)
	if scope and scope.Subscribe and jk.State then
		scope:Subscribe(jk.State, "settings.admin.prefix", function(newPrefix, oldPrefix)
			local prefix = tostring(newPrefix or model:Prefix())
			input.PlaceholderText = prefix .. "help"
			miniInput.PlaceholderText = prefix .. "command"
			if input.Text == "" or input.Text == oldPrefix then input.Text = model:Prompt() end
			if miniInput.Text == "" or miniInput.Text == oldPrefix then miniInput.Text = model:Prompt() end
			paintInput(input); paintInput(miniInput); render()
		end)
	end

	admin.OpenBar = function() setFullOpen(true) end
	admin.CloseBar = function() setFullOpen(false); setLiteOpen(false) end
	admin.ToggleBar = function() setFullOpen(not bar.Visible) end
	admin.OpenBar2 = function() setLiteOpen(true) end
	admin.CloseBar2 = function() setLiteOpen(false) end
	admin.ToggleBar2 = function() setLiteOpen(not miniBar.Visible) end
	return {
		Gui = gui, Bar = bar, LiteBar = miniBar,
		Open = admin.OpenBar, Close = admin.CloseBar, Toggle = admin.ToggleBar,
		OpenLite = admin.OpenBar2, CloseLite = admin.CloseBar2, ToggleLite = admin.ToggleBar2,
	}
end

return Panel
