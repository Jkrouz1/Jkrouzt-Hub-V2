-- Features/Universal/Server: server actions (TeleportToPlayer moved to Character: it moves your character, not the server). Rows are Buttons/Dropdowns; they act through public APIs.
local jk -- bound in Init; UI callbacks run only for initialized (available) modules

local function notify(title, text, level)
	if jk and jk.UI then
		jk.UI:Notify(title, text, level or "Info", 5)
	end
end

local function bind(env)
	jk = env.Jkrouzt
end

local hopping = false

local function serverHop()
	if hopping then
		return
	end
	hopping = true
	task.spawn(function()
		local ok, err = pcall(function()
			local url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100", game.PlaceId)
			local okGet, body = jk.Capabilities:Get("HTTP"):Invoke("Get", url)
			if not okGet then
				error("could not list servers: " .. tostring(body), 0)
			end
			local data = jk.Services.HttpService:JSONDecode(body)
			local candidates = {}
			for _, server in ipairs(type(data) == "table" and data.data or {}) do
				if server.id ~= game.JobId and server.playing and server.maxPlayers and server.playing < server.maxPlayers then
					candidates[#candidates + 1] = server.id
				end
			end
			if #candidates == 0 then
				error("no other open servers found", 0)
			end
			notify("Server hop", "Teleporting...", "Info")
			jk.Services.TeleportService:TeleportToPlaceInstance(game.PlaceId, candidates[math.random(#candidates)], jk.Services.Players.LocalPlayer)
		end)
		if not ok then
			notify("Server hop failed", tostring(err), "Error")
		end
		task.delay(5, function()
			hopping = false
		end)
	end)
end

return {
	{
		Name = "Rejoin",
		Description = "Reconnect to this server",
		Category = "Server",
		Type = "Feature",
		Init = bind,
		UI = {
			Control = "Button",
			Label = "REJOIN",
			OnClick = function()
				local service, player = jk.Services.TeleportService, jk.Services.Players.LocalPlayer
				if #jk.Services.Players:GetPlayers() <= 1 then
					service:Teleport(game.PlaceId, player)
				else
					service:TeleportToPlaceInstance(game.PlaceId, game.JobId, player)
				end
			end,
		},
	},
	{
		Name = "ServerHop",
		Description = "Join a different public server",
		Category = "Server",
		Type = "Feature",
		RequiredCapabilities = { "HTTP" },
		Init = bind,
		UI = { Control = "Button", Label = "HOP", OnClick = serverHop },
	},
	{
		Name = "CopyJobId",
		Description = "Copy this server's job ID",
		Category = "Server",
		Type = "Feature",
		RequiredCapabilities = { "Clipboard" },
		Init = bind,
		UI = {
			Control = "Button",
			Label = "COPY",
			OnClick = function()
				local ok = jk.Capabilities:Get("Clipboard"):Invoke("Set", game.JobId)
				notify("Job ID", ok and "Copied to clipboard" or "Clipboard write failed", ok and "Success" or "Error")
			end,
		},
	},
}
