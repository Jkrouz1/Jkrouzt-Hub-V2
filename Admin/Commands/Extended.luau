-- Admin/Commands/Extended: 41 additional local-client utility commands.
-- These commands operate on the current client/session; they do not invoke arbitrary source evaluation.
local function localPlayer(context)
	local services = context.Runtime and context.Runtime.Services
	return services and services.Players and services.Players.LocalPlayer
end

local function characterParts(context)
	local player = localPlayer(context)
	local character = player and player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return player, character, humanoid, root
end

local function resolvePlayer(context, query)
	local players = context.Runtime and context.Runtime.Services and context.Runtime.Services.Players
	if not players then return nil end
	local needle = tostring(query or ""):lower()
	if needle == "me" or needle == "self" then return players.LocalPlayer end
	for _, player in ipairs(players:GetPlayers()) do
		if player.Name:lower() == needle or player.DisplayName:lower() == needle then return player end
	end
	for _, player in ipairs(players:GetPlayers()) do
		if player.Name:lower():sub(1, #needle) == needle or player.DisplayName:lower():sub(1, #needle) == needle then return player end
	end
	return nil
end

local function setModule(context, name, enabled)
	local runtime = context.Runtime
	if not runtime or not runtime.Modules then return false, "module registry is unavailable" end
	local info
	for _, item in ipairs(runtime.Modules:List()) do
		if item.Name:lower() == name:lower() then info = item break end
	end
	if not info then return false, "module '" .. name .. "' is not registered" end
	local ok, reason = runtime.Modules:SetEnabled(info.Name, enabled)
	if not ok then return false, tostring(reason) end
	return true, info.Name .. (enabled and " enabled." or " disabled.")
end

local function definitions()
	return {
		{
			Name = "players", Category = "Players", Description = "List players currently in this server.",
			Execute = function(context)
				local players = context.Runtime.Services.Players
				local names = {}
				for _, player in ipairs(players:GetPlayers()) do
					names[#names + 1] = string.format("%s (@%s)%s", player.DisplayName, player.Name, player == players.LocalPlayer and " [you]" or "")
				end
				table.sort(names)
				return context.Result.Info(string.format("Players (%d/%d):\n%s", #names, players.MaxPlayers, table.concat(names, "\n")))
			end,
		},
		{
			Name = "whoami", Category = "Players", Description = "Show your local player identity and session IDs.",
			Execute = function(context)
				local player = localPlayer(context)
				if not player then return context.Result.Error("LocalPlayer is unavailable.", "PLAYER_UNAVAILABLE") end
				return context.Result.Info(string.format("Display name: %s\nUsername: %s\nUserId: %d\nPlaceId: %d", player.DisplayName, player.Name, player.UserId, game.PlaceId))
			end,
		},
		{
			Name = "position", Aliases = { "pos", "coords" }, Category = "Character", Description = "Show your character's current world coordinates.",
			Execute = function(context)
				local _, _, _, root = characterParts(context)
				if not root then return context.Result.Error("Character root part is unavailable.", "CHARACTER_UNAVAILABLE") end
				local p = root.Position
				return context.Result.Info(string.format("Position: X %.2f | Y %.2f | Z %.2f", p.X, p.Y, p.Z), { X = p.X, Y = p.Y, Z = p.Z })
			end,
		},
		{
			Name = "velocity", Category = "Character", Description = "Show your character root part's current velocity.",
			Execute = function(context)
				local _, _, _, root = characterParts(context)
				if not root then return context.Result.Error("Character root part is unavailable.", "CHARACTER_UNAVAILABLE") end
				local v = root.AssemblyLinearVelocity
				return context.Result.Info(string.format("Velocity: X %.2f | Y %.2f | Z %.2f", v.X, v.Y, v.Z))
			end,
		},
		{
			Name = "health", Category = "Character", Description = "Show current and maximum Humanoid health.",
			Execute = function(context)
				local _, _, humanoid = characterParts(context)
				if not humanoid then return context.Result.Error("Character Humanoid is unavailable.", "CHARACTER_UNAVAILABLE") end
				return context.Result.Info(string.format("Health: %.1f / %.1f | State: %s", humanoid.Health, humanoid.MaxHealth, humanoid:GetState().Name))
			end,
		},
		{
			Name = "respawn", Aliases = { "resetchar" }, Category = "Character", Description = "Reset your local character using the Humanoid state.",
			Execute = function(context)
				local _, _, humanoid = characterParts(context)
				if not humanoid then return context.Result.Error("Character Humanoid is unavailable.", "CHARACTER_UNAVAILABLE") end
				humanoid.Health = 0
				return context.Result.Success("Character reset requested.")
			end,
		},
		{
			Name = "sit", Category = "Character", Description = "Make your character sit.",
			Execute = function(context)
				local _, _, humanoid = characterParts(context)
				if not humanoid then return context.Result.Error("Character Humanoid is unavailable.", "CHARACTER_UNAVAILABLE") end
				humanoid.Sit = true
				return context.Result.Success("Character is sitting.")
			end,
		},
		{
			Name = "stand", Category = "Character", Description = "Ask your character to stand up.",
			Execute = function(context)
				local _, _, humanoid = characterParts(context)
				if not humanoid then return context.Result.Error("Character Humanoid is unavailable.", "CHARACTER_UNAVAILABLE") end
				humanoid.Sit = false
				humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
				return context.Result.Success("Character asked to stand.")
			end,
		},
		{
			Name = "walkspeed", Aliases = { "ws" }, Category = "Character", Description = "Set the Jkrouzt WalkSpeed module value (16–200).",
			Arguments = { { Name = "speed", Type = "number", Required = true, Min = 16, Max = 200 } },
			Execute = function(context, args)
				context.State:Set("settings.character.walkSpeed", args[1])
				local ok, reason = setModule(context, "WalkSpeed", true)
				if not ok then return context.Result.Error("Speed value saved but WalkSpeed could not start: " .. reason, "MODULE_ENABLE_FAILED") end
				return context.Result.Success("WalkSpeed set to " .. tostring(args[1]) .. ".")
			end,
		},
		{
			Name = "jumppower", Aliases = { "jp" }, Category = "Character", Description = "Set the Jkrouzt JumpPower module value (50–250).",
			Arguments = { { Name = "power", Type = "number", Required = true, Min = 50, Max = 250 } },
			Execute = function(context, args)
				context.State:Set("settings.character.jumpPower", args[1])
				local ok, reason = setModule(context, "JumpPower", true)
				if not ok then return context.Result.Error("Jump value saved but JumpPower could not start: " .. reason, "MODULE_ENABLE_FAILED") end
				return context.Result.Success("JumpPower set to " .. tostring(args[1]) .. ".")
			end,
		},
		{
			Name = "jump", Category = "Character", Description = "Request a jump from your current character.",
			Execute = function(context)
				local _, _, humanoid = characterParts(context)
				if not humanoid then return context.Result.Error("Character Humanoid is unavailable.", "CHARACTER_UNAVAILABLE") end
				humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
				return context.Result.Success("Jump requested.")
			end,
		},
		{
			Name = "hipheight", Category = "Character", Description = "Set current Humanoid HipHeight (0–20).",
			Arguments = { { Name = "height", Type = "number", Required = true, Min = 0, Max = 20 } },
			Execute = function(context, args)
				local _, _, humanoid = characterParts(context)
				if not humanoid then return context.Result.Error("Character Humanoid is unavailable.", "CHARACTER_UNAVAILABLE") end
				humanoid.HipHeight = args[1]
				return context.Result.Success("HipHeight set to " .. tostring(args[1]) .. ".")
			end,
		},
		{
			Name = "gravity", Category = "World", Description = "Set client-visible Workspace gravity (0–500).",
			Arguments = { { Name = "value", Type = "number", Required = true, Min = 0, Max = 500 } },
			Execute = function(context, args)
				local workspace = context.Runtime.Services:Get("Workspace")
				if not workspace then return context.Result.Error("Workspace is unavailable.", "SERVICE_UNAVAILABLE") end
				workspace.Gravity = args[1]
				return context.Result.Success("Workspace gravity set to " .. tostring(args[1]) .. " on this client.")
			end,
		},
		{
			Name = "fov", Category = "Camera", Description = "Set camera field of view (40–120 degrees).",
			Arguments = { { Name = "degrees", Type = "number", Required = true, Min = 40, Max = 120 } },
			Execute = function(context, args)
				context.State:Set("settings.visual.fieldOfView", args[1])
				local ok, reason = setModule(context, "FieldOfView", true)
				if not ok then return context.Result.Error("FOV value saved but the Jkrouzt FieldOfView feature could not start: " .. tostring(reason), "MODULE_ENABLE_FAILED") end
				return context.Result.Success("Jkrouzt FieldOfView enabled at " .. tostring(args[1]) .. " degrees.")
			end,
		},
		{
			Name = "resetfov", Category = "Camera", Description = "Reset camera field of view to 70 degrees.",
			Execute = function(context)
				context.State:Set("settings.visual.fieldOfView", 90)
				local info
				for _, item in ipairs(context.Runtime.Modules:List()) do if item.Name == "FieldOfView" then info = item break end end
				if info and info.Enabled then
					return context.Result.Success("Jkrouzt FieldOfView reset to its default 90 degrees.")
				end
				return context.Result.Success("FieldOfView default set to 90 degrees. Enable the Jkrouzt FieldOfView feature to apply it.")
			end,
		},
		{
			Name = "zoom", Category = "Camera", Description = "Lock camera zoom distance (0.5–100 studs).",
			Arguments = { { Name = "distance", Type = "number", Required = true, Min = 0.5, Max = 100 } },
			Execute = function(context, args)
				local player = localPlayer(context)
				if not player then return context.Result.Error("LocalPlayer is unavailable.", "PLAYER_UNAVAILABLE") end
				player.CameraMinZoomDistance, player.CameraMaxZoomDistance = args[1], args[1]
				return context.Result.Success("Camera zoom locked to " .. tostring(args[1]) .. " studs.")
			end,
		},
		{
			Name = "unzoom", Category = "Camera", Description = "Restore the normal camera zoom range.",
			Execute = function(context)
				local player = localPlayer(context)
				if not player then return context.Result.Error("LocalPlayer is unavailable.", "PLAYER_UNAVAILABLE") end
				player.CameraMinZoomDistance, player.CameraMaxZoomDistance = 0.5, 128
				return context.Result.Success("Camera zoom range restored.")
			end,
		},
		{
			Name = "time", Category = "World", Description = "Set local Lighting ClockTime (0–24).",
			Arguments = { { Name = "hour", Type = "number", Required = true, Min = 0, Max = 24 } },
			Execute = function(context, args)
				local lighting = context.Runtime.Services:Get("Lighting")
				if not lighting then return context.Result.Error("Lighting is unavailable.", "SERVICE_UNAVAILABLE") end
				lighting.ClockTime = args[1]
				return context.Result.Success("Local clock time set to " .. tostring(args[1]) .. ".")
			end,
		},
		{
			Name = "day", Category = "World", Description = "Set local Lighting to midday.",
			Execute = function(context)
				context.Runtime.Services:Get("Lighting").ClockTime = 14
				return context.Result.Success("Local time set to daytime.")
			end,
		},
		{
			Name = "night", Category = "World", Description = "Set local Lighting to midnight.",
			Execute = function(context)
				context.Runtime.Services:Get("Lighting").ClockTime = 0
				return context.Result.Success("Local time set to nighttime.")
			end,
		},
		{
			Name = "brightness", Category = "World", Description = "Set local Lighting brightness (0–10).",
			Arguments = { { Name = "value", Type = "number", Required = true, Min = 0, Max = 10 } },
			Execute = function(context, args)
				context.Runtime.Services:Get("Lighting").Brightness = args[1]
				return context.Result.Success("Local brightness set to " .. tostring(args[1]) .. ".")
			end,
		},
		{
			Name = "fullbright", Category = "Visual", Description = "Enable the Jkrouzt Fullbright module.",
			Execute = function(context)
				local ok, reason = setModule(context, "Fullbright", true)
				return ok and context.Result.Success(reason) or context.Result.Error(reason, "MODULE_ENABLE_FAILED")
			end,
		},
		{
			Name = "nofog", Category = "Visual", Description = "Remove local fog by moving FogEnd far away.",
			Execute = function(context)
				local lighting = context.Runtime.Services:Get("Lighting")
				lighting.FogStart, lighting.FogEnd = 0, 100000
				return context.Result.Success("Local fog distance extended.")
			end,
		},
		{
			Name = "fog", Category = "Visual", Description = "Set local fog start and end distances.",
			Arguments = { { Name = "start", Type = "number", Required = true, Min = 0, Max = 100000 }, { Name = "end", Type = "number", Required = true, Min = 0, Max = 100000 } },
			Execute = function(context, args)
				if args[2] < args[1] then return context.Result.Error("Fog end must be greater than or equal to fog start.", "INVALID_ARGUMENT") end
				local lighting = context.Runtime.Services:Get("Lighting")
				lighting.FogStart, lighting.FogEnd = args[1], args[2]
				return context.Result.Success(string.format("Local fog set to %.1f–%.1f.", args[1], args[2]))
			end,
		},
		{
			Name = "ambient", Category = "Visual", Description = "Set local ambient RGB color (each channel 0–255).",
			Arguments = { { Name = "red", Type = "number", Required = true, Min = 0, Max = 255 }, { Name = "green", Type = "number", Required = true, Min = 0, Max = 255 }, { Name = "blue", Type = "number", Required = true, Min = 0, Max = 255 } },
			Execute = function(context, args)
				context.Runtime.Services:Get("Lighting").Ambient = Color3.fromRGB(args[1], args[2], args[3])
				return context.Result.Success("Local ambient color updated.")
			end,
		},
		{
			Name = "noclip", Category = "Character", Description = "Enable the Jkrouzt Noclip module for your character.",
			Execute = function(context)
				local ok, reason = setModule(context, "Noclip", true)
				return ok and context.Result.Success(reason) or context.Result.Error(reason, "MODULE_ENABLE_FAILED")
			end,
		},
		{
			Name = "clip", Category = "Character", Description = "Disable the Jkrouzt Noclip module.",
			Execute = function(context)
				local ok, reason = setModule(context, "Noclip", false)
				return ok and context.Result.Success(reason) or context.Result.Error(reason, "MODULE_DISABLE_FAILED")
			end,
		},
		{
			Name = "flight", Category = "Character", Description = "Enable the Jkrouzt Flight module.",
			Execute = function(context)
				local ok, reason = setModule(context, "Flight", true)
				return ok and context.Result.Success(reason) or context.Result.Error(reason, "MODULE_ENABLE_FAILED")
			end,
		},
		{
			Name = "unflight", Category = "Character", Description = "Disable the Jkrouzt Flight module.",
			Execute = function(context)
				local ok, reason = setModule(context, "Flight", false)
				return ok and context.Result.Success(reason) or context.Result.Error(reason, "MODULE_DISABLE_FAILED")
			end,
		},
		{
			Name = "flyspeed", Category = "Character", Description = "Set the FlightSpeed module value (10–300).",
			Arguments = { { Name = "speed", Type = "number", Required = true, Min = 10, Max = 300 } },
			Execute = function(context, args)
				context.State:Set("settings.character.flightSpeed", args[1])
				local ok, reason = setModule(context, "FlightSpeed", true)
				if not ok then return context.Result.Error("Flight speed saved but slider module could not start: " .. reason, "MODULE_ENABLE_FAILED") end
				return context.Result.Success("Flight speed set to " .. tostring(args[1]) .. ".")
			end,
		},
		{
			Name = "esp", Category = "Visual", Description = "Enable the Jkrouzt player-highlight module.",
			Execute = function(context)
				local ok, reason = setModule(context, "ESP", true)
				return ok and context.Result.Success(reason) or context.Result.Error(reason, "MODULE_ENABLE_FAILED")
			end,
		},
		{
			Name = "unesp", Category = "Visual", Description = "Disable the Jkrouzt player-highlight module.",
			Execute = function(context)
				local ok, reason = setModule(context, "ESP", false)
				return ok and context.Result.Success(reason) or context.Result.Error(reason, "MODULE_DISABLE_FAILED")
			end,
		},
		{
			Name = "goto", Aliases = { "tp" }, Category = "Players", Description = "Move your local character near a matching player.",
			Arguments = { { Name = "player", Type = "string", Required = true } },
			Execute = function(context, args)
				local target = resolvePlayer(context, args[1])
				local _, _, _, root = characterParts(context)
				local targetRoot = target and target.Character and target.Character:FindFirstChild("HumanoidRootPart")
				if not root or not targetRoot then return context.Result.Error("Player or character root part was not found.", "TARGET_UNAVAILABLE") end
				root.CFrame = targetRoot.CFrame * CFrame.new(0, 0, 3)
				return context.Result.Success("Moved your local character near " .. target.Name .. ".")
			end,
		},
		{
			Name = "spectate", Category = "Camera", Description = "Set the local camera subject to a matching player's Humanoid.",
			Arguments = { { Name = "player", Type = "string", Required = true } },
			Execute = function(context, args)
				local target = resolvePlayer(context, args[1])
				local humanoid = target and target.Character and target.Character:FindFirstChildOfClass("Humanoid")
				if not target or not humanoid then return context.Result.Error("Target player or Humanoid is unavailable.", "TARGET_UNAVAILABLE") end
				context.State:Set("runtime.spectate.requestedUser", target.Name)
				local ok, reason = setModule(context, "Spectate", true)
				if not ok then return context.Result.Error("Could not start Jkrouzt Spectate: " .. tostring(reason), "MODULE_ENABLE_FAILED") end
				return context.Result.Success("Jkrouzt Spectate enabled for " .. target.Name .. ".")
			end,
		},
		{
			Name = "unspectate", Category = "Camera", Description = "Return the local camera to your own Humanoid.",
			Execute = function(context)
				local ok, reason = setModule(context, "Spectate", false)
				if not ok then return context.Result.Error("Could not stop Jkrouzt Spectate: " .. tostring(reason), "MODULE_DISABLE_FAILED") end
				context.State:Set("runtime.spectate.requestedUser", nil)
				return context.Result.Success("Jkrouzt Spectate disabled; camera restored by the feature lifecycle.")
			end,
		},
		{
			Name = "rejoin", Category = "Server", Description = "Request a teleport back into the current place.",
			Execute = function(context)
				local player = localPlayer(context)
				local teleport = context.Runtime.Services:Get("TeleportService")
				if not player or not teleport then return context.Result.Error("Player or TeleportService is unavailable.", "SERVICE_UNAVAILABLE") end
				task.spawn(function() pcall(function() teleport:TeleportToPlaceInstance(game.PlaceId, game.JobId, player) end) end)
				return context.Result.Info("Rejoin request submitted.")
			end,
		},
		{
			Name = "serverhop", Category = "Server", Description = "Find another public server and request a teleport to it.",
			Execute = function(context)
				local runtime = context.Runtime
				local player = localPlayer(context)
				local http = runtime.Capabilities:Get("HTTP")
				local teleport = runtime.Services:Get("TeleportService")
				if not player or not http or not teleport then return context.Result.Error("HTTP or teleport capability is unavailable.", "CAPABILITY_UNAVAILABLE") end
				task.spawn(function()
					local ok, err = pcall(function()
						local url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100", game.PlaceId)
						local got, body = http:Invoke("Get", url)
						if not got then error(tostring(body), 0) end
						local data = runtime.Services.HttpService:JSONDecode(body)
						local candidates = {}
						for _, server in ipairs(data.data or {}) do
							if server.id ~= game.JobId and server.playing and server.maxPlayers and server.playing < server.maxPlayers then candidates[#candidates + 1] = server.id end
						end
						if #candidates == 0 then error("no other public servers found", 0) end
						teleport:TeleportToPlaceInstance(game.PlaceId, candidates[math.random(1, #candidates)], player)
					end)
					if not ok and runtime.UI then pcall(runtime.UI.Notify, runtime.UI, "Server hop failed", tostring(err), "Error", 5) end
				end)
				return context.Result.Info("Server-hop lookup started.")
			end,
		},
		{
			Name = "copyjobid", Category = "Server", Description = "Copy the current server JobId when clipboard capability exists.",
			Execute = function(context)
				local clipboard = context.Runtime.Capabilities:Get("Clipboard")
				if not clipboard then return context.Result.Error("Clipboard capability is unavailable.", "CAPABILITY_UNAVAILABLE") end
				local ok, reason = clipboard:Invoke("Set", game.JobId)
				if not ok then return context.Result.Error("Clipboard write failed: " .. tostring(reason), "CLIPBOARD_FAILED") end
				return context.Result.Success("Current JobId copied.")
			end,
		},
		{
			Name = "antidle", Category = "Utility", Description = "Enable the Jkrouzt AntiIdle module.",
			Execute = function(context)
				local ok, reason = setModule(context, "AntiIdle", true)
				return ok and context.Result.Success(reason) or context.Result.Error(reason, "MODULE_ENABLE_FAILED")
			end,
		},
		{
			Name = "fpscap", Category = "Utility", Description = "Set the configured FPS cap (Off, 30, 60, 120, or 240).",
			Arguments = { { Name = "cap", Type = "string", Required = true } },
			Execute = function(context, args)
				local value = args[1]:lower()
				local accepted = { off = "Off", ["30"] = "30", ["60"] = "60", ["120"] = "120", ["240"] = "240" }
				local normalized = accepted[value]
				if not normalized then return context.Result.Error("FPS cap must be Off, 30, 60, 120, or 240.", "INVALID_ARGUMENT") end
				context.State:Set("settings.performance.fpsCap", normalized)
				local ok, reason = setModule(context, "FpsLimiter", true)
				if not ok then return context.Result.Error("FPS value saved but limiter could not start: " .. reason, "MODULE_ENABLE_FAILED") end
				return context.Result.Success("FPS cap set to " .. normalized .. ".")
			end,
		},
		{
			Name = "notify", Category = "Utility", Description = "Show a Jkrouzt notification with a short message.",
			Arguments = { { Name = "message", Type = "string", Required = true } },
			Execute = function(context, args)
				local ui = context.Runtime.UI
				local message = table.concat(args, " ")
				if not ui or type(ui.Notify) ~= "function" then return context.Result.Info(message) end
				ui:Notify("Jkrouzt Admin", message, "Info", 4)
				return context.Result.Success("Notification shown.")
			end,
		},
	}
end

return definitions
