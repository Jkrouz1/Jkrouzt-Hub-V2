-- UI/HomeDashboard: shared premium Home dashboard used by the Classic, Modern and Mobile styles.
-- Shows the hub identity, your profile, the current game, live server health, hub statistics and quick actions.
-- Read-only except for the quick-action buttons. Live values refresh once per second and stop automatically
-- when the dashboard is removed from the screen, so styles do not need to manage its lifetime.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Navigation = ctx.Require("Core/Navigation")
local ClientProtection = ctx.Require("Core/ClientProtection")

local HomeDashboard = {}

local FONT = Components.Font

local function greeting()
	local hour = tonumber(os.date("%H")) or 12
	if hour < 5 then return "Good night" end
	if hour < 12 then return "Good morning" end
	if hour < 18 then return "Good afternoon" end
	return "Good evening"
end

local function formatDuration(seconds)
	seconds = math.max(0, math.floor(seconds))
	local h, m, s = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60
	if h > 0 then return string.format("%dh %02dm", h, m) end
	return string.format("%dm %02ds", m, s)
end

local function formatAge(days)
	days = tonumber(days) or 0
	if days >= 365 then
		return string.format("%dy %dm", math.floor(days / 365), math.floor(days % 365 / 30))
	end
	return string.format("%dd", days)
end

local function short(text, n)
	text = tostring(text or "")
	if #text <= n then return text end
	return text:sub(1, n - 1) .. "…"
end

-- Builds the dashboard into `parent` (a UIListLayout container sorted by LayoutOrder).
-- opts: { Jk, Theme, WidthOffset (default -4), StartOrder (default 1) }.
-- Uses LayoutOrder StartOrder .. StartOrder + 5 and returns the next free order.
function HomeDashboard.Build(parent, opts)
	opts = opts or {}
	local jk = opts.Jk
	local T = opts.Theme or Components.Theme
	local widthOffset = opts.WidthOffset or -4
	local order = opts.StartOrder or 1
	local create = Components.New
	local services = jk.Services
	local players = services.Players
	local localPlayer = players.LocalPlayer

	local function card(name, height, color)
		local c = Components.Card(parent, { Name = name, Size = UDim2.new(1, widthOffset, 0, height), BackgroundColor3 = color or T.Surface2, StrokeTransparency = 0.62 })
		c.LayoutOrder = order
		order += 1
		return c
	end

	local function text(p, value, size, font, color, pos, ts)
		return Components.Label({ Parent = p, Text = value, Size = size, Font = font or FONT.Regular, TextColor3 = color or T.Text, Position = pos or UDim2.new(), TextSize = ts or 12, TextTruncate = Enum.TextTruncate.AtEnd })
	end

	local live = {} -- label references refreshed by the loop below

	-- ---- 1. Hero ----------------------------------------------------------------------------------
	local hero = card("HomeHero", 104, T.Surface2)
	local strip = create("Frame", { Size = UDim2.new(1, 0, 0, 3), BackgroundColor3 = T.Accent, BorderSizePixel = 0, Parent = hero }, {
		create("UIGradient", { Color = ColorSequence.new(T.AccentStrong or T.Accent, T.Accent), Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 0.7) }) }),
	})
	strip.ZIndex = hero.ZIndex + 1
	local name = (localPlayer and (localPlayer.DisplayName ~= "" and localPlayer.DisplayName or localPlayer.Name)) or "there"
	text(hero, "JKROUZT HUB  V2", UDim2.new(1, -130, 0, 14), FONT.Bold, T.Accent, UDim2.fromOffset(14, 14), 9)
	text(hero, greeting() .. ", " .. name, UDim2.new(1, -28, 0, 26), FONT.Bold, T.Text, UDim2.fromOffset(14, 30), 17)
	text(hero, "Free · open · no key system · no paid unlocks", UDim2.new(1, -28, 0, 16), FONT.Regular, T.Muted, UDim2.fromOffset(14, 58), 10)
	local status = Components.Status(hero, { Text = "REGISTRY LIVE", Tone = "Success", Size = UDim2.fromOffset(104, 22) })
	status.Position = UDim2.fromOffset(14, 77)
	local version = text(hero, "v" .. tostring(jk.Version or (jk.Config and jk.Config.Version) or "2"), UDim2.new(1, -140, 0, 18), FONT.Medium, T.Faint, UDim2.fromOffset(126, 79), 10)
	version.TextXAlignment = Enum.TextXAlignment.Right

	-- ---- 2. Profile ---------------------------------------------------------------------------------
	local profile = card("HomeProfile", 88)
	local avatar = create("ImageLabel", {
		Size = UDim2.fromOffset(60, 60), Position = UDim2.fromOffset(14, 14), BackgroundColor3 = T.Surface3, BorderSizePixel = 0,
		Image = localPlayer and ("rbxthumb://type=AvatarHeadShot&id=" .. localPlayer.UserId .. "&w=150&h=150") or "",
		Parent = profile,
	}, { Components.Corner(30), Components.Stroke(T.Accent, 0.5, 2) })
	avatar.ZIndex = profile.ZIndex + 1
	text(profile, "YOUR PROFILE", UDim2.new(1, -96, 0, 12), FONT.Bold, T.Faint, UDim2.fromOffset(86, 12), 8)
	text(profile, localPlayer and localPlayer.DisplayName or "Unknown", UDim2.new(1, -100, 0, 20), FONT.Bold, T.Text, UDim2.fromOffset(86, 25), 14)
	text(profile, localPlayer and ("@" .. localPlayer.Name) or "", UDim2.new(1, -100, 0, 14), FONT.Regular, T.Muted, UDim2.fromOffset(86, 45), 10)
	local membership = "Standard"
	pcall(function()
		local m = localPlayer.MembershipType.Name
		membership = (m == "None" or m == "NonMember") and "Standard" or m
	end)
	text(profile, string.format("Account %s  ·  ID %s  ·  %s", formatAge(localPlayer and localPlayer.AccountAge), localPlayer and tostring(localPlayer.UserId) or "?", membership),
		UDim2.new(1, -100, 0, 14), FONT.Medium, T.Accent, UDim2.fromOffset(86, 62), 9)

	-- ---- 3. Game ------------------------------------------------------------------------------------
	local gameCard = card("HomeGame", 112)
	local icon = create("ImageLabel", {
		Size = UDim2.fromOffset(60, 60), Position = UDim2.fromOffset(14, 14), BackgroundColor3 = T.Surface3, BorderSizePixel = 0,
		Image = (game.GameId and game.GameId > 0) and ("rbxthumb://type=GameIcon&id=" .. game.GameId .. "&w=150&h=150") or "",
		Parent = gameCard,
	}, { Components.Corner(12), Components.Stroke(T.BorderSoft, 0.6, 1) })
	icon.ZIndex = gameCard.ZIndex + 1
	text(gameCard, "CURRENT GAME", UDim2.new(1, -96, 0, 12), FONT.Bold, T.Faint, UDim2.fromOffset(86, 12), 8)
	local gameName = text(gameCard, short(game.Name, 40), UDim2.new(1, -100, 0, 20), FONT.Bold, T.Text, UDim2.fromOffset(86, 25), 14)
	local creator = text(gameCard, "Loading details…", UDim2.new(1, -100, 0, 14), FONT.Regular, T.Muted, UDim2.fromOffset(86, 45), 10)
	text(gameCard, string.format("Place %s  ·  Universe %s", tostring(game.PlaceId), tostring(game.GameId)), UDim2.new(1, -100, 0, 14), FONT.Medium, T.Accent, UDim2.fromOffset(86, 62), 9)
	local packLabel = text(gameCard, "Universal features only", UDim2.new(1, -28, 0, 14), FONT.Medium, T.Faint, UDim2.fromOffset(14, 88), 9)

	task.spawn(function()
		local ok, info = pcall(function()
			return services.MarketplaceService:GetProductInfo(game.PlaceId)
		end)
		if ok and type(info) == "table" and gameName.Parent then
			gameName.Text = short(info.Name or game.Name, 40)
			local who = info.Creator and info.Creator.Name
			creator.Text = who and ("by " .. tostring(who)) or "Creator unavailable"
		elseif creator.Parent then
			creator.Text = "Details unavailable (private or test place)"
		end
	end)

	-- Count features per category to describe the active game pack.
	local total, enabled, available = 0, 0, 0
	local activeGamePacks = {}
	for _, info in ipairs(jk.Modules:List({ Type = "Feature" })) do
		if not info.Hidden and (not opts.Navigation or Navigation.CategoryVisible(opts.Navigation, info.Category)) then
			total += 1
			if info.Enabled then enabled += 1 end
			if info.Availability == "Available" then available += 1 end
			if info.Category == "MM2" or info.Category == "Brookhaven" or info.Category == "SATKIA" then activeGamePacks[info.Category] = true end
		end
	end
	local packNames = {}
	if activeGamePacks.MM2 then packNames[#packNames + 1] = "Murder Mystery 2" end
	if activeGamePacks.Brookhaven then packNames[#packNames + 1] = "Brookhaven" end
	if activeGamePacks.SATKIA then packNames[#packNames + 1] = "Survive and Kill the Killers in Area 51" end
	if #packNames > 0 then
		packLabel.Text = "Game pack active: " .. table.concat(packNames, " + ")
		packLabel.TextColor3 = T.Success
	end

	-- ---- 4. Live server and 5. Hub statistics (2-column tile grids) ---------------------------------
	local function tileGrid(nameText, titleText, tiles)
		local rows = math.ceil(#tiles / 2)
		local height = 28 + rows * 56 + 6
		local grid = card(nameText, height)
		text(grid, titleText, UDim2.new(1, -28, 0, 14), FONT.Bold, T.Faint, UDim2.fromOffset(14, 10), 8)
		local holder = create("Frame", { Size = UDim2.new(1, -20, 0, rows * 56), Position = UDim2.fromOffset(10, 28), BackgroundTransparency = 1, Parent = grid }, {
			create("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 50), CellPadding = UDim2.fromOffset(8, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		})
		for index, tile in ipairs(tiles) do
			local stat = Components.Stat(holder, { Name = tile.Key, Label = tile.Label, Value = tile.Value, ValueColor = tile.Color or T.Text, Size = UDim2.new(), BackgroundColor3 = T.Surface })
			stat.LayoutOrder = index
			for _, child in ipairs(stat:GetChildren()) do
				if child:IsA("TextLabel") and child.TextSize >= 15 then live[tile.Key] = child end
			end
		end
	end

	local maxPlayers = players.MaxPlayers
	tileGrid("HomeServer", "LIVE SERVER", {
		{ Key = "players", Label = "Players", Value = string.format("%d / %d", #players:GetPlayers(), maxPlayers) },
		{ Key = "ping", Label = "Ping", Value = "--" },
		{ Key = "fps", Label = "FPS", Value = "--" },
		{ Key = "serverAge", Label = "Server age", Value = "--" },
	})

	local executorName = "Unknown"
	pcall(function()
		local ok, name, ver = jk.Capabilities:Get("Runtime"):Invoke("ExecutorName")
		if ok and name then executorName = short(name .. (ver and (" " .. ver) or ""), 22) end
	end)
	local generation = tonumber(jk.Generation) or 1
	local styleName = (jk.UI and jk.UI.GetStyle and jk.UI:GetStyle()) or "Unknown"
	tileGrid("HomeHub", "JKROUZT HUB", {
		{ Key = "regens", Label = "Regenerations", Value = tostring(math.max(0, generation - 1)), Color = T.Accent },
		{ Key = "uptime", Label = "Hub uptime", Value = formatDuration(jk.Runtime and jk.Runtime:Uptime() or 0) },
		{ Key = "enabled", Label = "Enabled / total", Value = string.format("%d / %d", enabled, total), Color = T.Success },
		{ Key = "available", Label = "Available here", Value = tostring(available) },
		{ Key = "executor", Label = "Executor", Value = executorName },
		{ Key = "style", Label = "Interface", Value = tostring(styleName) },
	})

	-- ---- 6. Quick actions ---------------------------------------------------------------------------
	local actions = card("HomeActions", 140)
	if opts.ZIndex then actions.ZIndex = opts.ZIndex end
	text(actions, "QUICK ACTIONS", UDim2.new(1, -28, 0, 14), FONT.Bold, T.Faint, UDim2.fromOffset(14, 10), 8)
	local holder = create("Frame", { Size = UDim2.new(1, -20, 0, 98), Position = UDim2.fromOffset(10, 30), BackgroundTransparency = 1, Parent = actions }, {
		create("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 24), CellPadding = UDim2.fromOffset(8, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	local function notify(title, body, level)
		if jk.UI and jk.UI.Notify then pcall(jk.UI.Notify, jk.UI, title, body, level or "Info", 3) end
	end
	local function copy(value, label)
		local ok, result = pcall(function() return jk.Capabilities:Get("Clipboard"):Invoke("Set", value) end)
		local done = ok and result ~= false
		notify(label, done and "Copied to clipboard" or "Clipboard unavailable", done and "Success" or "Warn")
	end
	local buttons = {
		{ "Copy Job ID", function() copy(game.JobId, "Job ID") end },
		{ "Copy Place ID", function() copy(tostring(game.PlaceId), "Place ID") end },
		{ "Rejoin", function()
			local ts = services.TeleportService
			if #players:GetPlayers() <= 1 then ts:Teleport(game.PlaceId, localPlayer) else ts:TeleportToPlaceInstance(game.PlaceId, game.JobId, localPlayer) end
		end },
		{ "Open Console", function()
			local ok, reason = jk.Modules:SetEnabled("ConsoleView", true)
			if not ok then notify("Console", tostring(reason or "Unavailable"), "Warn") end
		end },
		{ "Game Risk Check", function()
			local report = ClientProtection.Assess(jk)
			notify("Game Risk Check", report.Headline .. " " .. report.Decision .. " Open Settings > Security for the detailed report.", report.Status == "caution" and "Warning" or "Info")
			if jk.Log then jk.Log:Info("Home Game Risk Check completed: status=%s logs=%d signals=%d", tostring(report.Status), report.LogsScanned, report.SignalCount or 0) end
		end },
		{ "Supported Games", function()
			if type(opts.Navigate) == "function" then opts.Navigate("Supported Games") end
		end },
	}
	for index, def in ipairs(buttons) do
		local b = Components.Button({ Name = "Action" .. index, Size = UDim2.new(), Text = def[1], TextSize = 10, BackgroundColor3 = T.Surface3, CornerRadius = 6, Parent = holder }, def[2])
		b.LayoutOrder = index
	end

	-- ---- live refresh -------------------------------------------------------------------------------
	task.spawn(function()
		local frames = {}
		local conn = services.RunService.Heartbeat:Connect(function(dt)
			frames[#frames + 1] = dt
			if #frames > 30 then table.remove(frames, 1) end
		end)
		local stats = services:Get("Stats")
		while hero.Parent do
			local total = 0
			for _, dt in ipairs(frames) do total += dt end
			local fps = total > 0 and math.floor(#frames / total + 0.5) or 0
			local okPing, ping = pcall(function() return stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
			local function set(key, value, color)
				local l = live[key]
				if l and l.Parent then l.Text = value; if color then l.TextColor3 = color end end
			end
			set("players", string.format("%d / %d", #players:GetPlayers(), maxPlayers))
			set("ping", okPing and string.format("%d ms", math.floor(ping)) or "--", okPing and (ping < 120 and T.Success or ping < 250 and T.Warning or T.Danger) or T.Text)
			set("fps", tostring(fps), fps >= 50 and T.Success or fps >= 30 and T.Warning or T.Danger)
			set("serverAge", formatDuration(services.Workspace.DistributedGameTime))
			set("uptime", formatDuration(jk.Runtime and jk.Runtime:Uptime() or 0))
			task.wait(1)
		end
		conn:Disconnect()
	end)

	return order
end

return HomeDashboard
