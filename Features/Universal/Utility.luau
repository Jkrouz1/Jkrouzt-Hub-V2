-- Features/Universal/Utility: quality-of-life and performance modules.
local function notify(jk, title, text, level, duration)
	if jk.UI then
		jk.UI:Notify(title, text, level or "Info", duration or 5)
	end
end

return {
	{
		Name = "AntiIdle",
		Description = "Prevents the idle disconnect",
		Category = "Utility",
		Type = "Feature",
		DefaultState = false,
		UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local player = jk.Services.Players.LocalPlayer
			local virtualUser = jk.Services:Get("VirtualUser")
			if not virtualUser then
				error("VirtualUser unavailable", 0)
			end
			scope:Connect(player.Idled, function()
				virtualUser:CaptureController()
				virtualUser:ClickButton2(Vector2.new())
			end)
		end,
	},
	{
		Name = "FpsLimiter",
		Description = "Caps the frame rate (Off leaves the game's cap alone)",
		Category = "Utility",
		Type = "Feature",
		DefaultState = true,
		RequiredCapabilities = { "Performance" },
		UI = { Control = "Dropdown", StatePath = "settings.performance.fpsCap", Value = "Off", Options = { "Off", "30", "60", "120", "240" }, Width = 96 },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local function apply()
				local cap = tonumber(jk.State:Get("settings.performance.fpsCap"))
				if cap and cap >= 15 and cap <= 1000 then
					jk.Capabilities:Get("Performance"):Invoke("SetFpsCap", cap)
				end
			end
			apply()
			scope:Subscribe(jk.State, "settings.performance.fpsCap", apply)
		end,
	},
	{
		Name = "PerformanceAlerts",
		Description = "Warns about latency spikes and low FPS",
		Category = "Utility",
		Type = "Feature",
		DefaultState = false,
		UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local stats = jk.Services:Get("Stats")
			local pings, frames = {}, {}
			local lastPingAlert, lastFpsAlert = -math.huge, -math.huge
			scope:Connect(jk.Services.RunService.Heartbeat, function(dt)
				frames[#frames + 1] = dt
				if #frames > 10 then
					table.remove(frames, 1)
				end
			end)
			scope:Spawn(function()
				while true do
					task.wait(5)
					local okPing, ping = pcall(function()
						return stats.Network.ServerStatsItem["Data Ping"]:GetValue()
					end)
					if okPing and type(ping) == "number" then
						if #pings >= 5 then
							local sum = 0
							for _, value in ipairs(pings) do
								sum += value
							end
							local baseline = sum / #pings
							-- Adaptive: a spike is relative to this player's own normal latency.
							if ping > math.max(120, baseline * 1.75) and os.clock() - lastPingAlert > 60 then
								lastPingAlert = os.clock()
								notify(jk, "High latency", string.format("%dms (usually ~%dms)", math.floor(ping), math.floor(baseline)), "Warn")
							end
						end
						pings[#pings + 1] = ping
						if #pings > 30 then
							table.remove(pings, 1)
						end
					end
					if #frames >= 10 then
						local total = 0
						for _, dt in ipairs(frames) do
							total += dt
						end
						local fps = #frames / total
						if fps < 20 and os.clock() - lastFpsAlert > 60 then
							lastFpsAlert = os.clock()
							notify(jk, "Low FPS", string.format("%d FPS", math.floor(fps)), "Warn")
						end
					end
				end
			end)
		end,
	},
}
