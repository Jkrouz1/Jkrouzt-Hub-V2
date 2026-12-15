-- Admin/UI/EmbeddedCenter: command center embedded directly in the Hub's Admin category.
-- Two panes share one card: "Run" (command bar, suggestions, recent commands, structured result) and
-- "Directory" (search, categories, usage). Every action goes through the shared engine via CommandBarModel;
-- this file never parses, validates or executes commands itself.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Effects = ctx.Require("UI/Effects")
local Result = ctx.Require("Admin/Result")
local CommandBarModel = ctx.Require("Admin/CommandBarModel")

local EmbeddedCenter = {}

function EmbeddedCenter.Mount(parent, jk, scope, theme, order)
	local T = {
		Surface = theme and (theme.Surface2 or theme.Surface) or Color3.fromRGB(20, 22, 28),
		Surface2 = theme and (theme.Surface3 or theme.Surface2) or Color3.fromRGB(28, 31, 39),
		Border = theme and (theme.BorderSoft or theme.Border) or Color3.fromRGB(63, 68, 82),
		Text = theme and theme.Text or Color3.fromRGB(243, 245, 249),
		Muted = theme and (theme.Muted or theme.Faint) or Color3.fromRGB(161, 168, 182),
		Accent = theme and theme.Accent or Color3.fromRGB(116, 159, 255),
		Success = theme and theme.Success or Color3.fromRGB(104, 216, 150),
		Danger = theme and theme.Danger or Color3.fromRGB(238, 113, 118),
		Warning = theme and theme.Warning or Color3.fromRGB(240, 188, 96),
	}
	local function create(className, props, children) return Components.New(className, props, children) end
	local function connect(signal, callback)
		if scope and scope.Connect then scope:Connect(signal, callback) else signal:Connect(callback) end
	end
	local function onCleanup(fn)
		if scope and scope.OnCleanup then scope:OnCleanup(fn) end
	end
	local uis = jk.Services and jk.Services.UserInputService
	local touch = uis and uis.TouchEnabled == true
	local rowH, chipH, tabH, dirRowH = touch and 40 or 32, touch and 32 or 26, touch and 34 or 28, touch and 56 or 48
	local function reduced() return Effects.Reduced(jk) end
	local model = CommandBarModel.new(function() return jk.Admin end)

	local card = create("Frame", { Name = "AdminCommandCenter", Parent = parent, Size = UDim2.new(1, -4, 0, touch and 340 or 316), BackgroundColor3 = T.Surface, BorderSizePixel = 0, LayoutOrder = order or 1, ClipsDescendants = true }, { Components.Corner(10), Components.Stroke(T.Border, 0.45, 1) })
	Effects.TitleBackdrop(card, { Size = UDim2.new(1, 0, 0, 42), Transparency = 0.82 })
	local function label(parentFrame, text, size, position, color, textSize, font)
		return Components.Label({ Parent = parentFrame, Text = text, Size = size, Position = position, Font = font or Components.Font.Regular, TextColor3 = color or T.Text, TextSize = textSize or 11, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center, BackgroundTransparency = 1, TextWrapped = true })
	end
	label(card, "COMMAND CENTER", UDim2.new(1, -24, 0, 18), UDim2.fromOffset(12, 8), T.Text, 13, Components.Font.Bold)
	local subtitle = label(card, "Command directory · shared with chat and the F4 bar", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 25), T.Muted, 9)
	subtitle.TextTruncate = Enum.TextTruncate.AtEnd
	Effects.Divider(card, { Position = UDim2.fromOffset(0, 41), Size = UDim2.new(1, 0, 0, 6), Color = T.Border })

	-- Tabs -------------------------------------------------------------------------------------------------
	local tabsY = 50
	local runTab = create("TextButton", { Name = "TabRun", Parent = card, Position = UDim2.fromOffset(12, tabsY), Size = UDim2.new(0.5, -15, 0, tabH), BorderSizePixel = 0, Text = "Run", Font = Components.Font.Bold, TextSize = 11, AutoButtonColor = true, BackgroundColor3 = T.Surface2, TextColor3 = T.Muted }, { Components.Corner(7) })
	local dirTab = create("TextButton", { Name = "TabDirectory", Parent = card, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, tabsY), Size = UDim2.new(0.5, -15, 0, tabH), BorderSizePixel = 0, Text = "Directory", Font = Components.Font.Bold, TextSize = 11, AutoButtonColor = true, BackgroundColor3 = T.Surface2, TextColor3 = T.Muted }, { Components.Corner(7) })
	local paneY = tabsY + tabH + 8
	local function newPane(name)
		return create("Frame", { Name = name, Parent = card, Position = UDim2.fromOffset(0, paneY), Size = UDim2.new(1, 0, 1, -(paneY + 8)), BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false })
	end
	local runPane, dirPane = newPane("RunPane"), newPane("DirectoryPane")

	-- Run pane ---------------------------------------------------------------------------------------------
	local inputStroke = Components.Stroke(T.Accent, 0.42, 1)
	local input = create("TextBox", { Name = "CommandInput", Parent = runPane, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -100, 0, rowH), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, ClearTextOnFocus = false, PlaceholderText = model:Prefix() .. "help", Text = model:Prompt(), TextColor3 = T.Text, PlaceholderColor3 = T.Muted, Font = Components.Font.Regular, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 2 }, { Components.Corner(7), inputStroke, create("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }) })
	local run = create("TextButton", { Name = "RunButton", Parent = runPane, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.fromOffset(76, rowH), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Text = "RUN", TextColor3 = Color3.fromRGB(18, 16, 25), Font = Components.Font.Bold, TextSize = 10, ZIndex = 2 }, { Components.Corner(7) })
	local glow = Effects.FocusGlow(input, scope, { Stroke = inputStroke, StrokeRest = 0.42, StrokeActive = 0.1, Pad = 16, Rest = 1, Active = 0.5, Reduced = reduced })
	local hint = label(runPane, "", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, rowH + 4), T.Muted, 9)
	hint.TextTruncate = Enum.TextTruncate.AtEnd
	local chipsY = rowH + 24
	local chips = create("ScrollingFrame", { Name = "Chips", Parent = runPane, Position = UDim2.fromOffset(12, chipsY), Size = UDim2.new(1, -24, 0, chipH), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollingDirection = Enum.ScrollingDirection.X }, { create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }) })
	local resultY = chipsY + chipH + 8
	local resultStroke = Components.Stroke(T.Border, 0.7, 1)
	local resultView = create("ScrollingFrame", { Name = "ResultView", Parent = runPane, Position = UDim2.fromOffset(12, resultY), Size = UDim2.new(1, -24, 1, -(resultY)), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = T.Accent, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y }, { Components.Corner(7), resultStroke, create("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }) })
	local resultLabel = create("TextLabel", { Name = "ResultText", Parent = resultView, BackgroundTransparency = 1, Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Text = "Ready. Type a command, or open the Directory to browse.", TextColor3 = T.Muted, Font = Components.Font.Regular, TextSize = 11, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top })

	local LEVEL_COLOR = { success = T.Success, info = T.Text, error = T.Danger }
	local STROKE_COLOR = { success = T.Success, info = T.Accent, error = T.Danger }
	local cancelPulse = function() end
	onCleanup(function() cancelPulse() end)
	local function showResult(value)
		local level = Result.Level(value)
		local message = tostring(value and value.Message or "Command returned no result.")
		resultLabel.Text = Result.Glyph(value) .. "  " .. message
		resultLabel.TextColor3 = LEVEL_COLOR[level]
		resultView.CanvasPosition = Vector2.new(0, 0)
		cancelPulse()
		cancelPulse = Effects.PulseStroke(resultStroke, STROKE_COLOR[level], 0.7, reduced())
	end
	local function showStatus(text, color)
		resultLabel.Text = text
		resultLabel.TextColor3 = color or T.Muted
	end

	local function clearChildren(container)
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("GuiObject") then child:Destroy() end
		end
	end
	local function makeChip(text, layoutOrder, activate)
		local chip = create("TextButton", { Name = "Chip", Parent = chips, Size = UDim2.new(0, 0, 0, chipH - 4), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = T.Surface2, BorderSizePixel = 0, LayoutOrder = layoutOrder, Text = text, TextColor3 = T.Text, Font = Components.Font.Medium, TextSize = 10, AutoButtonColor = true }, { Components.Corner(chipH), Components.Stroke(T.Border, 0.6, 1), create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }) })
		connect(chip.Activated, activate)
		return chip
	end
	local function setInput(text, focus)
		input.Text = model:EnsurePrefix(text)
		input.CursorPosition = #input.Text + 1
		if focus then input:CaptureFocus() end
	end
	-- Suggestions while typing; recent commands while the box is empty. Both come from the shared engine.
	local function refreshChips()
		clearChildren(chips)
		local text = input.Text
		local index = 0
		if model:IsPromptOnly(text) then
			for _, recent in ipairs(model:Recent(5)) do
				index += 1
				makeChip(recent, index, function() setInput(recent, true) end)
			end
		else
			for _, suggestion in ipairs(model:Suggestions(text, 6)) do
				if suggestion.Insert then
					index += 1
					local insert = suggestion.Insert
					makeChip(suggestion.Alias and (suggestion.Label .. "  (" .. suggestion.Alias .. ")") or suggestion.Label, index, function() setInput(insert, true) end)
				end
			end
		end
	end
	local function refreshHint()
		local text = input.Text
		if model:IsPromptOnly(text) then
			hint.Text = touch and "Tap a recent command or open the Directory." or "Tab completes · Up/Down recall recent commands · Esc clears"
			hint.TextColor3 = T.Muted
			return
		end
		local check = model:Validate(text)
		if check.Level == "ok" then
			hint.Text = "Enter: " .. tostring(check.Usage or check.Message)
			hint.TextColor3 = T.Muted
		elseif check.Level == "warning" then
			hint.Text = tostring(check.Usage or "") .. "  —  " .. tostring(check.Message)
			hint.TextColor3 = T.Warning
		elseif check.Level == "error" then
			hint.Text = tostring(check.Message)
			hint.TextColor3 = T.Danger
		else
			hint.Text = ""
		end
	end
	local function refreshRun()
		refreshHint()
		refreshChips()
	end

	local busy = false
	local function submit()
		if busy then return end -- one action can never run a command twice (Enter + RUN, double tap)
		local text = input.Text
		if model:IsPromptOnly(text) then return end
		busy = true
		run.Text = "…"
		local _, failure = model:Submit(text)
		if failure then showResult(Result.Error(failure, "SUBMIT_FAILED")) end
		input.Text = model:Prompt()
		input.CursorPosition = #input.Text + 1
		-- A published result reaches showResult through the engine listener; nothing else to render here.
		run.Text = "RUN"
		busy = false
		refreshRun()
		if not touch then
			task.defer(function() if input.Parent then input:CaptureFocus() end end)
		end
	end
	connect(run.Activated, submit)
	connect(input.FocusLost, function(enterPressed)
		glow.Set(false)
		if enterPressed then submit() end
	end)
	connect(input.Focused, function()
		glow.Set(true)
		input.PlaceholderText = model:Prefix() .. "help"
		if input.Text == "" then setInput(model:Prompt(), false)
		elseif model:IsPromptOnly(input.Text) then input.CursorPosition = #input.Text + 1 end
	end)
	connect(input:GetPropertyChangedSignal("Text"), function()
		if input.Text:find("[\t\r\n]") then
			input.Text = (input.Text:gsub("[\t\r\n]", "")) -- Tab/Enter must never end up inside a command
			return
		end
		model:OnTextChanged(input.Text)
		refreshRun()
	end)
	connect(input.InputBegan, function(inputObject)
		local key = inputObject.KeyCode
		if key == Enum.KeyCode.Up then
			local text = model:Previous(input.Text)
			if text then setInput(text, false) end
		elseif key == Enum.KeyCode.Down then
			local text = model:Next()
			if text then setInput(text, false) end
		elseif key == Enum.KeyCode.Tab then
			local completed = model:Complete(input.Text)
			if completed then setInput(completed, false) end
		elseif key == Enum.KeyCode.Escape then
			input.Text = ""
			pcall(function() input:ReleaseFocus() end)
		end
	end)

	-- Directory pane ---------------------------------------------------------------------------------------
	local search = create("TextBox", { Name = "CommandSearch", Parent = dirPane, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 0, rowH - 4), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, ClearTextOnFocus = false, PlaceholderText = "Search commands, aliases, categories…", Text = "", TextColor3 = T.Text, PlaceholderColor3 = T.Muted, Font = Components.Font.Regular, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left }, { Components.Corner(7), Components.Stroke(T.Border, 0.6, 1), create("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }) })
	local catY = rowH
	local categoryRow = create("ScrollingFrame", { Name = "Categories", Parent = dirPane, Position = UDim2.fromOffset(12, catY), Size = UDim2.new(1, -24, 0, chipH), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollingDirection = Enum.ScrollingDirection.X }, { create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }) })
	local listY = catY + chipH + 6
	local directory = create("ScrollingFrame", { Name = "CommandDirectory", Parent = dirPane, Position = UDim2.fromOffset(12, listY), Size = UDim2.new(1, -24, 1, -listY), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = T.Accent, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y }, { create("UIPadding", { PaddingBottom = UDim.new(0, 3) }), create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })

	local selectedCategory = nil
	local currentTab = "run"
	local function currentAdmin() return model:Admin() end
	local renderDirectory, setTabInternal

	local function renderCategories()
		clearChildren(categoryRow)
		local admin = currentAdmin()
		if not admin then return end
		local total = #admin:ListCommands()
		local function chip(name, text, layoutOrder)
			local selected = selectedCategory == name
			local button = create("TextButton", { Name = "Category_" .. tostring(name or "All"), Parent = categoryRow, Size = UDim2.new(0, 0, 0, chipH - 4), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = selected and T.Accent or T.Surface2, BorderSizePixel = 0, LayoutOrder = layoutOrder, Text = text, TextColor3 = selected and Color3.fromRGB(18, 16, 25) or T.Text, Font = Components.Font.Medium, TextSize = 10, AutoButtonColor = true }, { Components.Corner(chipH), create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }) })
			connect(button.Activated, function()
				selectedCategory = name
				renderCategories()
				renderDirectory()
			end)
		end
		chip(nil, "All " .. total, 0)
		for index, category in ipairs(admin:Categories()) do chip(category.Name, category.Name .. " " .. category.Count, index) end
	end

	renderDirectory = function()
		clearChildren(directory)
		local admin = currentAdmin()
		if not admin then
			create("TextLabel", { Parent = directory, Size = UDim2.new(1, -4, 0, 24), BackgroundTransparency = 1, LayoutOrder = 1, Text = "Admin runtime is starting…", TextColor3 = T.Muted, Font = Components.Font.Regular, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left })
			return
		end
		local query = search.Text:match("^%s*(.-)%s*$") or ""
		local filter = { Category = selectedCategory }
		if query ~= "" then filter.Query = query end
		local commands = admin:ListCommands(filter)
		subtitle.Text = tostring(#admin:ListCommands()) .. " commands · shared with chat and the F4 bar"
		if #commands == 0 then
			create("TextLabel", { Parent = directory, Size = UDim2.new(1, -4, 0, 34), BackgroundTransparency = 1, LayoutOrder = 1, Text = "No command matches “" .. query .. "”. Try an alias or a category name.", TextColor3 = T.Muted, Font = Components.Font.Regular, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true })
			return
		end
		local layoutOrder, lastCategory = 0, nil
		for _, command in ipairs(commands) do
			if not selectedCategory and command.Category ~= lastCategory then
				lastCategory = command.Category
				layoutOrder += 1
				label(directory, string.upper(command.Category), UDim2.new(1, -4, 0, 18), UDim2.new(), T.Accent, 9, Components.Font.Bold).LayoutOrder = layoutOrder
			end
			layoutOrder += 1
			local row = create("TextButton", { Name = "Command_" .. command.Name, Parent = directory, Size = UDim2.new(1, -4, 0, dirRowH), BackgroundColor3 = T.Surface2, BorderSizePixel = 0, LayoutOrder = layoutOrder, Text = "", AutoButtonColor = true }, { Components.Corner(6) })
			local usage = label(row, admin.Prefix .. command.Usage, UDim2.new(1, -16, 0, 18), UDim2.fromOffset(8, 5), T.Text, 11, Components.Font.Bold)
			usage.TextTruncate = Enum.TextTruncate.AtEnd
			local detail = command.Description
			if #command.Aliases > 0 then detail ..= "  ·  aliases: " .. table.concat(command.Aliases, ", ") end
			local description = label(row, detail, UDim2.new(1, -16, 1, -26), UDim2.fromOffset(8, 23), T.Muted, 9)
			description.TextYAlignment = Enum.TextYAlignment.Top
			description.TextTruncate = Enum.TextTruncate.AtEnd
			connect(row.Activated, function()
				setTabInternal("run")
				setInput(admin.Prefix .. command.Name .. " ", true)
			end)
		end
	end

	-- Tabs behaviour ---------------------------------------------------------------------------------------
	local function paintTabs()
		local runActive = currentTab == "run"
		runTab.BackgroundColor3 = runActive and T.Accent or T.Surface2
		runTab.TextColor3 = runActive and Color3.fromRGB(18, 16, 25) or T.Muted
		dirTab.BackgroundColor3 = runActive and T.Surface2 or T.Accent
		dirTab.TextColor3 = runActive and T.Muted or Color3.fromRGB(18, 16, 25)
	end
	setTabInternal = function(name)
		currentTab = name
		runPane.Visible = name == "run"
		dirPane.Visible = name == "directory"
		paintTabs()
		if name == "directory" then
			pcall(function() input:ReleaseFocus() end)
			renderCategories()
			renderDirectory()
		else
			if input.Text == "" then setInput(model:Prompt(), false) end
			refreshRun()
		end
	end
	connect(runTab.Activated, function() setTabInternal("run") end)
	connect(dirTab.Activated, function() setTabInternal("directory") end)
	connect(search:GetPropertyChangedSignal("Text"), function()
		if currentTab == "directory" then renderDirectory() end
	end)
	setTabInternal("run")

	-- Engine attachment (re-attaches if the Admin runtime restarts) ---------------------------------------
	local connectedEngine, disconnectResult
	local function attach()
		local admin = currentAdmin()
		if admin and admin.Engine and connectedEngine ~= admin.Engine then
			if disconnectResult then disconnectResult() end
			connectedEngine = admin.Engine
			disconnectResult = admin.Engine:OnResult(showResult)
			input.PlaceholderText = admin.Prefix .. "help"
			refreshRun()
			if currentTab == "directory" then renderCategories(); renderDirectory() end
		end
	end
	onCleanup(function()
		if disconnectResult then disconnectResult() end
		disconnectResult, connectedEngine = nil, nil
	end)
	if scope and scope.Subscribe and jk.State then
		scope:Subscribe(jk.State, "admin.status", function() attach() end)
		scope:Subscribe(jk.State, "settings.admin.prefix", function(newPrefix, oldPrefix)
			input.PlaceholderText = tostring(newPrefix or model:Prefix()) .. "help"
			if input.Text == "" or input.Text == oldPrefix then setInput(model:Prompt(), false)
			elseif type(oldPrefix) == "string" and oldPrefix ~= "" and input.Text:sub(1, #oldPrefix) == oldPrefix then setInput(input.Text, false) end
			refreshRun()
			if currentTab == "directory" then renderDirectory() end
		end)
	end
	if scope and scope.Spawn then
		scope:Spawn(function()
			while not currentAdmin() do task.wait(0.1) end
			attach()
		end)
	else
		task.defer(attach)
	end
	return card
end

return EmbeddedCenter
