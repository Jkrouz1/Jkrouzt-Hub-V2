-- Features/Universal/Console: console logger, live console view, copy and diagnose.
-- Read-only: listens to LogService.MessageOut and shows what the client already prints.
-- No remotes, no game changes. The capture connection and the view are removed on Stop.
local MAX_LINES = 1000   -- ring buffer size
local VIEW_LINES = 150   -- lines rendered in the live view

local buffer = {}
local listeners = {}
local attachCount, attachConn = 0, nil
local jkRef, viewer, lastReport

local KINDS = {
	[Enum.MessageType.MessageOutput]  = { tag = "OUT",  color = "#E6E6E6", rank = 1 },
	[Enum.MessageType.MessageInfo]    = { tag = "INFO", color = "#7AA2FF", rank = 1 },
	[Enum.MessageType.MessageWarning] = { tag = "WARN", color = "#FFB547", rank = 2 },
	[Enum.MessageType.MessageError]   = { tag = "ERR",  color = "#FF5C5C", rank = 3 },
}

local HINTS = {
	{ "Infinite yield possible", "A WaitForChild never resolved: the object name is wrong or it does not exist yet." },
	{ "attempt to index nil", "A script used a value that was nil: check that the object exists before using it." },
	{ "is not a valid member", "A child or property name does not exist on that object (typo or game update)." },
	{ "HTTP 429", "Too many web requests: slow down or add a delay between requests." },
	{ "HttpService", "Web requests may be disabled or blocked in this experience." },
	{ "Failed to load", "An asset or script failed to load: check the id and your connection." },
	{ "attempt to call a nil value", "A function does not exist (missing executor function or wrong name)." },
	{ "ScriptContext", "A script errored: read the line right after it for the script name and line number." },
}

local function notify(title, text, level)
	if jkRef and jkRef.UI then
		jkRef.UI:Notify(title, text, level or "Info", 4)
	end
end

local function fire()
	for _, fn in pairs(listeners) do
		fn()
	end
end

local function push(message, messageType)
	local kind = KINDS[messageType] or KINDS[Enum.MessageType.MessageOutput]
	buffer[#buffer + 1] = { time = os.date("%H:%M:%S"), tag = kind.tag, color = kind.color, rank = kind.rank, text = tostring(message) }
	if #buffer > MAX_LINES then
		table.remove(buffer, 1)
	end
	fire()
end

-- Reference-counted capture so the logger toggle and the view can run independently.
local function attach(jk, scope)
	if attachCount == 0 then
		local logService = jk.Services:Get("LogService")
		if not logService then
			error("LogService unavailable", 0)
		end
		if #buffer == 0 then
			pcall(function()
				for _, entry in ipairs(logService:GetLogHistory()) do
					push(entry.message, entry.messageType)
				end
			end)
		end
		attachConn = logService.MessageOut:Connect(push)
	end
	attachCount += 1
	scope:OnCleanup(function()
		attachCount -= 1
		if attachCount <= 0 and attachConn then
			attachConn:Disconnect()
			attachConn, attachCount = nil, 0
		end
	end)
end

local function plainText(minRank)
	local lines = {}
	for _, e in ipairs(buffer) do
		if e.rank >= (minRank or 1) then
			lines[#lines + 1] = string.format("[%s] [%s] %s", e.time, e.tag, e.text)
		end
	end
	return table.concat(lines, "\n")
end

local function escape(text)
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function diagnose()
	local counts = { OUT = 0, INFO = 0, WARN = 0, ERR = 0 }
	local groups, order = {}, {}
	local sources = {}
	for _, e in ipairs(buffer) do
		counts[e.tag] += 1
		if e.rank >= 2 then
			local key = e.tag .. " " .. e.text:gsub("%d+", "#"):sub(1, 110)
			if not groups[key] then
				groups[key] = { tag = e.tag, text = e.text, n = 0 }
				order[#order + 1] = key
			end
			groups[key].n += 1
			local src = e.text:match("[Ss]cript '([^']+)'") or e.text:match("^([%w_%.%-/]+):%d+")
			if src then
				sources[src] = (sources[src] or 0) + 1
			end
		end
	end
	table.sort(order, function(a, b)
		if groups[a].n ~= groups[b].n then return groups[a].n > groups[b].n end
		return a < b
	end)

	local out = {}
	out[#out + 1] = string.format("Console diagnosis: %d lines | %d errors | %d warnings | %d info/output",
		#buffer, counts.ERR, counts.WARN, counts.OUT + counts.INFO)
	if counts.ERR == 0 and counts.WARN == 0 then
		out[#out + 1] = "No errors or warnings captured."
	else
		out[#out + 1] = "Top problems:"
		for i = 1, math.min(5, #order) do
			local g = groups[order[i]]
			out[#out + 1] = string.format("  %d. [%s] x%d  %s", i, g.tag, g.n, g.text:sub(1, 140))
		end
		local srcList = {}
		for name, n in pairs(sources) do srcList[#srcList + 1] = { name, n } end
		table.sort(srcList, function(a, b) return a[2] > b[2] end)
		if #srcList > 0 then
			out[#out + 1] = "Most frequent sources:"
			for i = 1, math.min(3, #srcList) do
				out[#out + 1] = string.format("  - %s (%d)", srcList[i][1], srcList[i][2])
			end
		end
		local shown = {}
		for _, key in ipairs(order) do
			local g = groups[key]
			for _, hint in ipairs(HINTS) do
				if not shown[hint[1]] and string.find(g.text, hint[1], 1, true) then
					shown[hint[1]] = true
					out[#out + 1] = "Hint: " .. hint[2]
				end
			end
		end
	end
	lastReport = table.concat(out, "\n")
	return lastReport, counts
end

local function copyText(text)
	local cap = jkRef and jkRef.Capabilities and jkRef.Capabilities:Get("Clipboard")
	if not cap then return false end
	local ok, result = pcall(function() return cap:Invoke("Set", text) end)
	return ok and result ~= false
end

-- ---- live view ---------------------------------------------------------------------------------
local function buildViewer(jk, scope)
	local okGui, container = jk.Capabilities:Get("Rendering"):Invoke("GetGuiParent")
	if not okGui or not container then
		error("no container available for the console view", 0)
	end
	local uis = jk.Services.UserInputService
	-- Same palette as the Modern renderer (UI/Styles/Modern T) so the console reads as part of the hub.
	local P = {
		Background = Color3.fromRGB(9, 10, 13), Surface = Color3.fromRGB(17, 19, 23), Surface3 = Color3.fromRGB(27, 31, 37),
		Border = Color3.fromRGB(66, 72, 84), Text = Color3.fromRGB(243, 245, 249), Muted = Color3.fromRGB(158, 165, 178),
		Faint = Color3.fromRGB(100, 108, 121), Accent = Color3.fromRGB(116, 159, 255),
	}
	local gui = scope:Instance(Instance.new("ScreenGui"))
	gui.Name = "JkrouztConsole"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false -- stay below Roblox's top bar
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	pcall(function() gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
	-- Above the hub workspace, below the toast layer (toasts are always top-most; see UI/Notifications).
	pcall(function()
		local top = 0
		for _, sibling in ipairs(container:GetChildren()) do
			if sibling:IsA("ScreenGui") and sibling ~= gui and sibling.Name ~= "JkrouztToasts" and sibling.Name ~= "JkrouztIntro" and sibling.Name ~= "JkrouztStyleChooser" then
				top = math.max(top, sibling.DisplayOrder)
			end
		end
		gui.DisplayOrder = top + 1
	end)
	gui.Parent = container

	local okGroup, frame = pcall(Instance.new, "CanvasGroup")
	local isGroup = okGroup and frame ~= nil
	if not isGroup then frame = Instance.new("Frame") end
	frame.Name = "ConsoleWindow"
	frame.AnchorPoint = Vector2.new(1, 0)
	-- Scales with narrow screens (never wider than the viewport) and is capped on large ones.
	frame.Size = UDim2.new(0.94, 0, 0, 300)
	frame.Position = UDim2.new(1, -8, 0, 8)
	frame.BackgroundColor3 = P.Surface
	frame.BorderSizePixel = 0
	frame.Parent = gui
	local limit = Instance.new("UISizeConstraint"); limit.MinSize = Vector2.new(260, 200); limit.MaxSize = Vector2.new(420, 360); limit.Parent = frame
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 14); corner.Parent = frame
	local stroke = Instance.new("UIStroke"); stroke.Color = P.Border; stroke.Transparency = 0.34; stroke.Parent = frame
	local entry = Instance.new("UIScale"); entry.Scale = 0.96; entry.Parent = frame
	if isGroup then frame.GroupTransparency = 1 end
	do -- short entrance, same feel as the hub panels
		local TweenService = game:GetService("TweenService")
		local info = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		pcall(function() TweenService:Create(entry, info, { Scale = 1 }):Play() end)
		if isGroup then pcall(function() TweenService:Create(frame, info, { GroupTransparency = 0 }):Play() end) end
	end

	local accentBar = Instance.new("Frame")
	accentBar.Size = UDim2.fromOffset(78, 2); accentBar.Position = UDim2.fromOffset(16, 0)
	accentBar.BackgroundColor3 = P.Accent; accentBar.BorderSizePixel = 0; accentBar.Parent = frame

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -56, 0, 30)
	title.Position = UDim2.fromOffset(14, 6)
	title.BackgroundTransparency = 1
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Font = Enum.Font.GothamBold
	title.TextSize = 13
	title.TextColor3 = P.Text
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.Text = "JKROUZT  /  CONSOLE"
	title.Parent = frame

	local function makeButton(text, x, y, w, h, parent)
		local b = Instance.new("TextButton")
		b.Position = UDim2.new(x, 2, 0, y)
		b.Size = UDim2.new(w, -4, 0, h)
		b.BackgroundColor3 = P.Surface3
		b.BorderSizePixel = 0
		b.AutoButtonColor = true
		b.Font = Enum.Font.GothamBold
		b.TextSize = 10
		b.TextColor3 = P.Text
		b.Text = text
		b.Parent = parent
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = b
		local st = Instance.new("UIStroke"); st.Color = P.Border; st.Transparency = 0.6; st.Parent = b
		return b
	end

	local close = makeButton("X", 1, 6, 0, 28, frame)
	close.Position = UDim2.new(1, -40, 0, 6)
	close.Size = UDim2.fromOffset(32, 28)

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, -20, 0, 28)
	bar.Position = UDim2.fromOffset(10, 40)
	bar.BackgroundTransparency = 1
	bar.Parent = frame

	local scroll = Instance.new("ScrollingFrame")
	scroll.Position = UDim2.fromOffset(10, 76)
	scroll.Size = UDim2.new(1, -20, 1, -86)
	scroll.BackgroundColor3 = P.Background
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 4
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = frame
	local sc = Instance.new("UICorner"); sc.CornerRadius = UDim.new(0, 8); sc.Parent = scroll
	scroll.ScrollBarImageColor3 = P.Faint
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	local pad = Instance.new("UIPadding"); pad.PaddingLeft = UDim.new(0, 6); pad.PaddingRight = UDim.new(0, 6); pad.PaddingTop = UDim.new(0, 4); pad.Parent = scroll

	local body = Instance.new("TextLabel")
	body.Size = UDim2.new(1, -4, 0, 0)
	body.Position = UDim2.fromOffset(0, 0)
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.BackgroundTransparency = 1
	body.RichText = true
	body.TextWrapped = true
	body.TextXAlignment = Enum.TextXAlignment.Left
	body.TextYAlignment = Enum.TextYAlignment.Top
	body.Font = Enum.Font.Code
	body.TextSize = 12
	body.TextColor3 = P.Text
	body.Text = ""
	body.Parent = scroll

	local state = { minRank = 1, paused = false, dirty = true, report = nil }

	local function render()
		state.dirty = false
		if state.report then
			body.Text = escape(state.report)
			return
		end
		local picked = {}
		for i = #buffer, 1, -1 do
			local e = buffer[i]
			if e.rank >= state.minRank then
				picked[#picked + 1] = string.format('<font color="%s">[%s] %s</font>', e.color, e.tag, escape(e.text))
				if #picked >= VIEW_LINES then break end
			end
		end
		local lines = {}
		for i = #picked, 1, -1 do lines[#lines + 1] = picked[i] end
		if #lines == 0 then
			body.Text = '<font color="#9EA5B2">' .. (#buffer == 0 and "No output captured yet. Lines appear here as the game logs them." or "Nothing matches this filter. Choose ALL to see everything.") .. '</font>'
		else
			body.Text = table.concat(lines, "\n")
		end
		task.defer(function()
			scroll.CanvasPosition = Vector2.new(0, math.max(0, scroll.AbsoluteCanvasSize.Y))
		end)
	end

	local labels = { "ALL", "WARN", "ERR", "PAUSE", "COPY", "DIAG", "CLEAR" }
	local buttons = {}
	for i, text in ipairs(labels) do
		buttons[text] = makeButton(text, (i - 1) / #labels, 0, 1 / #labels, 24, bar)
	end

	local function setFilter(rank)
		state.minRank, state.report, state.dirty = rank, nil, true
	end
	scope:Connect(buttons.ALL.MouseButton1Click, function() setFilter(1) end)
	scope:Connect(buttons.WARN.MouseButton1Click, function() setFilter(2) end)
	scope:Connect(buttons.ERR.MouseButton1Click, function() setFilter(3) end)
	scope:Connect(buttons.PAUSE.MouseButton1Click, function()
		state.paused = not state.paused
		buttons.PAUSE.Text = state.paused and "RESUME" or "PAUSE"
		state.dirty = true
	end)
	scope:Connect(buttons.COPY.MouseButton1Click, function()
		local ok = copyText(plainText(state.minRank))
		notify("Console", ok and "Log copied to clipboard" or "Clipboard unavailable", ok and "Success" or "Warn")
	end)
	scope:Connect(buttons.DIAG.MouseButton1Click, function()
		state.report = (diagnose())
		state.dirty = true
	end)
	scope:Connect(buttons.CLEAR.MouseButton1Click, function()
		table.clear(buffer)
		state.report, state.dirty = nil, true
	end)
	scope:Connect(close.MouseButton1Click, function()
		if jk.Modules and jk.Modules.SetEnabled then
			pcall(jk.Modules.SetEnabled, jk.Modules, "ConsoleView", false)
		else
			gui.Enabled = false
		end
	end)

	-- Drag by the title area (mouse or touch).
	local dragging, dragStart, startPos
	scope:Connect(title.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, dragStart, startPos = true, input.Position, frame.Position
		end
	end)
	scope:Connect(uis.InputChanged, function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - dragStart
			frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
	scope:Connect(uis.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)

	local id = {}
	listeners[id] = function() state.dirty = true end
	scope:OnCleanup(function() listeners[id] = nil; viewer = nil end)
	scope:Spawn(function()
		while true do
			if state.dirty and not state.paused then render() end
			task.wait(0.2)
		end
	end)

	viewer = {
		ShowReport = function(text) state.report, state.dirty = text, true end,
	}
end

local function needCapture(name)
	if attachCount == 0 then
		notify(name, "Turn on ConsoleLogger or ConsoleView first", "Warn")
		return false
	end
	return true
end

return {
	{
		Name = "ConsoleLogger",
		Description = "Captures the client console (output, info, warnings, errors) into a 1000-line buffer",
		Category = "Console",
		Type = "Feature",
		DefaultState = false,
		UI = { Control = "Toggle" },
		Init = function(env) jkRef = env.Jkrouzt end,
		Start = function(env)
			jkRef = env.Jkrouzt
			attach(env.Jkrouzt, env.Scope)
		end,
	},
	{
		Name = "ConsoleView",
		Description = "Opens a live, draggable console window with filters, copy and diagnose",
		Category = "Console",
		Type = "Feature",
		DefaultState = false,
		RequiredCapabilities = { "Rendering" },
		UI = { Control = "Toggle" },
		Start = function(env)
			jkRef = env.Jkrouzt
			attach(env.Jkrouzt, env.Scope)
			buildViewer(env.Jkrouzt, env.Scope)
		end,
	},
	{
		Name = "ConsoleCopy",
		Description = "Copies the captured console log to the clipboard",
		Category = "Console",
		Type = "Feature",
		RequiredCapabilities = { "Clipboard" },
		Init = function(env) jkRef = env.Jkrouzt end,
		UI = {
			Control = "Button",
			Label = "COPY",
			Width = 80,
			OnClick = function()
				if not needCapture("Console copy") then return end
				local ok = copyText(plainText(1))
				notify("Console", ok and (#buffer .. " lines copied") or "Clipboard write failed", ok and "Success" or "Error")
			end,
		},
	},
	{
		Name = "ConsoleDiagnose",
		Description = "Summarizes errors and warnings, repeated problems, and likely causes",
		Category = "Console",
		Type = "Feature",
		Init = function(env) jkRef = env.Jkrouzt end,
		UI = {
			Control = "Button",
			Label = "DIAGNOSE",
			Width = 96,
			OnClick = function()
				if not needCapture("Console diagnose") then return end
				local report, counts = diagnose()
				if viewer then viewer.ShowReport(report) end
				local copied = copyText(report)
				notify("Console diagnosis",
					string.format("%d errors, %d warnings%s", counts.ERR, counts.WARN, copied and " (report copied)" or ""),
					counts.ERR > 0 and "Warn" or "Success")
			end,
		},
	},
	{
		Name = "ConsoleClear",
		Description = "Clears the captured console buffer",
		Category = "Console",
		Type = "Feature",
		Init = function(env) jkRef = env.Jkrouzt end,
		UI = {
			Control = "Button",
			Label = "CLEAR",
			Width = 80,
			OnClick = function()
				table.clear(buffer)
				fire()
				notify("Console", "Buffer cleared")
			end,
		},
	},
}
