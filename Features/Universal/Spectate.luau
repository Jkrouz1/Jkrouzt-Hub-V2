-- Features/Universal/Spectate: local camera spectating. Only changes your own camera subject;
-- no remotes, no movement, no effect on other players. The original camera is restored on Stop.
local session -- { step = function(direction) } while Spectate is running, otherwise nil

local function notify(jk, title, text)
	if jk and jk.UI then
		jk.UI:Notify(title, text, "Info", 3)
	end
end

local jkRef

return {
	{
		Name = "Spectate",
		Description = "Spectate other players with your camera; use Prev/Next to cycle through everyone",
		Category = "Utility",
		Type = "Feature",
		DefaultState = false,
		UI = {
            Control = "Group", Gap = 6, Width = 250,
            Controls = {
                { Caption = "Spectating", Control = "Toggle", Width = 62 },
                -- Live target readout (State-bound Status badge): "Off", "Searching" or the player being viewed.
                { Caption = "Now viewing", Control = "Status", Tone = "Info", Width = 150, StatePath = "runtime.spectate.target" },
                { Caption = "Previous player", Control = "Button", Label = "PREV", Width = 66, OnClick = function() if session then session.step(-1) else notify(jkRef, "Spectate", "Turn Spectate on first") end end },
                { Caption = "Next player", Control = "Button", Label = "NEXT", Width = 66, OnClick = function() if session then session.step(1) else notify(jkRef, "Spectate", "Turn Spectate on first") end end },
            },
        },
		Init = function(env)
			jkRef = env.Jkrouzt
			if jkRef.State:Get("runtime.spectate.target") == nil then jkRef.State:Set("runtime.spectate.target", "Off") end
		end,
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local function setStatus(text) jk.State:Set("runtime.spectate.target", text) end
			setStatus("Searching")
			local players = jk.Services.Players
			local camera = jk.Services.Workspace.CurrentCamera
			if not camera then
				error("no camera available", 0)
			end
			local localPlayer = players.LocalPlayer
			local originalSubject = camera.CameraSubject
			local originalType = camera.CameraType
			local target, index = nil, 0

			local function others()
				local list = {}
				for _, p in ipairs(players:GetPlayers()) do
					if p ~= localPlayer then
						list[#list + 1] = p
					end
				end
				table.sort(list, function(a, b) return a.Name:lower() < b.Name:lower() end)
				return list
			end

			local function restore()
				pcall(function()
					local character = localPlayer.Character
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					camera.CameraType = originalType
					camera.CameraSubject = humanoid or originalSubject
				end)
			end

			local function apply()
				if not target then return end
				local character = target.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					camera.CameraType = Enum.CameraType.Custom
					camera.CameraSubject = humanoid
				end
			end

			local function select(player)
				target = player
				apply()
				if player then
					setStatus(player.Name)
					notify(jk, "Spectating", player.Name)
				end
			end

			local function step(direction)
				local list = others()
				if #list == 0 then
					target = nil
					restore()
					setStatus("No players")
					notify(jk, "Spectate", "No other players in the server")
					return
				end
				local current = table.find(list, target)
				index = current and (((current - 1 + direction) % #list) + 1) or 1
				select(list[index])
			end

			session = { step = step }
			scope:OnCleanup(function()
				session = nil
				restore()
				setStatus("Off")
			end)

			-- Admin requests use the same feature lifecycle as the menu toggle.
			-- Subscribe while active so `spectate <player>` can change the target
			-- without stopping/restarting the feature or creating a second camera owner.
			local function applyRequestedTarget(requestedName)
				if type(requestedName) ~= "string" or requestedName == "" then return end
				local needle = requestedName:lower()
				for _, candidate in ipairs(others()) do
					if candidate.Name:lower() == needle or candidate.DisplayName:lower() == needle then
						select(candidate)
						return
					end
				end
				notify(jk, "Spectate", "Could not find " .. requestedName)
			end
			scope:Subscribe(jk.State, "runtime.spectate.requestedUser", applyRequestedTarget, { Immediate = true })
			if not target then step(1) end
			jk.State:Set("runtime.spectate.requestedUser", nil)

			-- Keep following through respawns; move on if the target leaves.
			scope:Connect(players.PlayerRemoving, function(player)
				if player == target then
					target = nil
					task.defer(step, 1)
				end
			end)
			scope:Connect(jk.Services.RunService.Heartbeat, function()
				if target and target.Character then
					local humanoid = target.Character:FindFirstChildOfClass("Humanoid")
					if humanoid and camera.CameraSubject ~= humanoid then
						camera.CameraSubject = humanoid
					end
				end
			end)

		end,
	},
	{
		Name = "SpectatePrev",
		Hidden = true,
		Description = "Spectate the previous player (Spectate must be on)",
		Category = "Utility",
		Type = "Feature",
		DefaultState = false,
		UI = {
			Control = "Button",
			Label = "PREV",
			Width = 80,
			OnClick = function()
				if session then session.step(-1) else notify(jkRef, "Spectate", "Turn Spectate on first") end
			end,
		},
	},
	{
		Name = "SpectateNext",
		Hidden = true,
		Description = "Spectate the next player (Spectate must be on)",
		Category = "Utility",
		Type = "Feature",
		DefaultState = false,
		UI = {
			Control = "Button",
			Label = "NEXT",
			Width = 80,
			OnClick = function()
				if session then session.step(1) else notify(jkRef, "Spectate", "Turn Spectate on first") end
			end,
		},
	},
}
