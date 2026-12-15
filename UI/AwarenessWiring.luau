-- UI/AwarenessWiring: connects the notice manager, the security prompt and the notice sources to the running hub.
-- Start(jk) is idempotent (once per runtime) and is called by the Interface after the first interface exists, because notices
-- are shown through jk.UI:Notify. Sources, all read-only observers of state the hub already has:
--   persistence  runtime.persistence transitions (save failed / recovered / unreadable settings file / unavailable)
--   theme        runtime.theme published by the Interface when a theme is applied (recovered, repaired, low contrast)
--   assets       AssetResolver.Status() a few seconds after start (no loader API / missing files)
--   effects      EffectManager status listener (an effect was stopped by the cost guard or an error)
--   security     gateway notices, startup reminder when protection is reduced, invalid security settings, telemetry failures
--   environment  OPT-IN scene-brightness hint (heuristic; advice only, never changes the interface)
-- Everything is posted through Awareness, so the user can switch categories off and read the log in Settings.
local ctx = ...
local Awareness = ctx.Require("Core/Awareness")
local Environment = ctx.Require("Core/Environment")
local Persistence = ctx.Require("Core/Persistence")
local AssetResolver = ctx.Require("UI/AssetResolver")
local EffectManager = ctx.Require("UI/EffectManager")
local SecurityPrompt = ctx.Require("UI/SecurityPrompt")
local Gateway = ctx.Require("Core/Security/Gateway")

local Wiring = {}
local SAMPLE_SECONDS = 15

-- hostGetter() -> the active renderer's ScreenGui (used to place the security prompt).
function Wiring.Start(jk, hostGetter)
	if jk._awarenessStarted then
		return jk.Awareness
	end
	jk._awarenessStarted = true
	local cleanups = {}
	local function onCleanup(fn) cleanups[#cleanups + 1] = fn end

	local awareness = Awareness.new({
		State = jk.State,
		Now = os.time,
		Notify = function(title, body, level, seconds)
			if not (jk.UI and jk.UI.Notify) then
				error("interface is not ready")
			end
			jk.UI:Notify(title, body, level, seconds)
		end,
	})
	jk.Awareness = awareness
	local function post(...) return awareness:Post(...) end

	-- ---- security prompt + gateway hooks
	local prompt = SecurityPrompt.Create(jk, hostGetter)
	jk.SecurityPrompt = prompt
	onCleanup(function() prompt:Shutdown() end)
	local security = jk.Security
	if security then
		security:SetConfirm(function(request) return prompt:Ask(request) end)
		security:SetNotice(function(info)
			post(info.Category, info.Key, info.Title, info.Body, info.Level, { Urgent = true })
		end)
		security:SetTelemetryResult(function(status, detail)
			if status == "failed" then
				post("security", "telemetry_failed", "Security report not sent", "The webhook report could not be delivered (" .. tostring(detail) .. "). Security decisions are not affected. Check the URL in Settings > Security.", "Warning", { Cooldown = 1800 })
			end
		end)
		local cfg = security:Config()
		local info = Gateway.Describe(cfg.Mode)
		if cfg.Mode ~= "full" and cfg.ReducedNotice then
			post("security", "startup_mode", "Security: " .. info.Label, info.Detail .. " Change this in Settings > Security.", "Warning", { Urgent = true })
		end
		if #cfg.Problems > 0 then
			post("security", "config_problems", "Security settings repaired", "Some saved security settings were invalid; safe defaults are in use (" .. cfg.Problems[1] .. (#cfg.Problems > 1 and (" and " .. (#cfg.Problems - 1) .. " more") or "") .. "). Review Settings > Security.", "Warning", { Urgent = true })
		end
	end

	-- ---- persistence
	local lastState
	local function checkPersistence()
		local status = Persistence.Status(jk)
		if status.State == "failed" and lastState ~= "failed" then
			post("persistence", "save_failed", "Settings could not be saved", tostring(status.LastError) .. ". Your changes are kept in memory and retried; they may be lost if the game closes. See Settings > Awareness.", "Error")
		elseif lastState == "failed" and status.State == "ok" then
			post("persistence", "save_recovered", "Settings saved again", "Saving works again and the pending changes were written.", "Success", { Cooldown = 30 })
		end
		lastState = status.State
	end
	local initial = Persistence.Status(jk)
	if initial.Load == "recovered" or initial.Load == "defaults" then
		post("persistence", "load_" .. initial.Load, initial.Load == "recovered" and "Settings restored from backup" or "Settings could not be read", initial.LoadDetail, "Warning")
	elseif initial.State == "unavailable" then
		post("persistence", "unavailable", "Settings will not be saved", initial.LoadDetail or "No file access.", "Warning")
	end
	lastState = initial.State
	onCleanup(jk.State:Subscribe(Persistence.STATUS_PATH, checkPersistence))

	-- ---- theme (published by the Interface at every apply)
	local function checkTheme()
		local theme = jk.State:Get("runtime.theme")
		if type(theme) ~= "table" then return end
		if theme.Recovered then
			post("theme", "recovered:" .. tostring(theme.Reason), "Theme problem", "The saved theme could not be used (" .. tostring(theme.Reason) .. "). " .. (theme.Kind == "custom" and "Invalid values were replaced by the base colors. Open Settings > Theme and press Save in the editor to keep the repair." or "The Default theme is in use. Pick another in Settings > Theme."), "Warning")
		end
		if theme.Issue then
			post("theme", "contrast:" .. tostring(theme.Name) .. ":" .. tostring(theme.Issue), "Low contrast in \"" .. tostring(theme.Name) .. "\"", tostring(theme.Issue) .. " (computed from the theme's colors). Adjust it in Settings > Theme, or ignore this if it looks fine to you.", "Info", { Cooldown = 86400 })
		end
	end
	checkTheme()
	onCleanup(jk.State:Subscribe("runtime.theme", checkTheme))

	-- ---- assets (loaded lazily as pages render, so look a little later)
	task.delay(4, function()
		local status = AssetResolver.Status()
		if not status.ApiAvailable then
			post("assets", "no_api", "Icons and textures unavailable", "This executor does not provide getcustomasset, so bundled icons cannot load. Built-in drawn icons and text fallbacks are in use.", "Info", { Cooldown = 86400 })
		elseif status.Missing > 0 then
			post("assets", "missing", "Asset files not found", status.Missing .. " icon/texture file(s) were not found in the workspace (first: " .. tostring(status.MissingPaths[1]) .. "). Copy the Assets folder next to the script, then re-execute.", "Info", { Cooldown = 86400 })
		end
	end)

	-- ---- effects stopped by the cost guard or an error
	onCleanup(EffectManager.Get(jk):Subscribe(function()
		for _, entry in ipairs(EffectManager.Get(jk):Status()) do
			if entry.State == "stopped" then
				post("effects", "stopped:" .. entry.Name, entry.Name .. " paused", tostring(entry.Reason) .. ". Change any effect in Settings > Effects & Motion to retry, or turn effects off.", "Info", { Cooldown = 1800 })
			end
		end
	end))

	-- ---- scene brightness hint: OPT-IN, advice only (never changes the interface)
	local token = 0
	local function sampleOnce()
		local ok, inputs = pcall(function()
			local lighting = game:GetService("Lighting")
			return { ClockTime = lighting.ClockTime, Brightness = lighting.Brightness, Ambient = lighting.Ambient, OutdoorAmbient = lighting.OutdoorAmbient, ExposureCompensation = lighting.ExposureCompensation }
		end)
		if not ok then return end
		local estimate = Environment.EstimateBrightness(inputs)
		local previous = jk.State:Get("runtime.environment")
		local bucket = Environment.Bucket(estimate, type(previous) == "table" and previous.Bucket or nil)
		jk.State:Set("runtime.environment", { Estimate = estimate or 0, Bucket = bucket, At = os.time() })
		local themeInfo = jk.State:Get("runtime.theme")
		local advice = Environment.Advice(bucket, type(themeInfo) == "table" and themeInfo.Light == true)
		if advice then
			post("environment", advice.Key, advice.Title, advice.Body, "Info", { Cooldown = 3600 })
		end
	end
	local function loop(mine)
		if mine ~= token or not awareness:IsEnabled("environment") then return end
		sampleOnce()
		task.delay(SAMPLE_SECONDS, function() loop(mine) end)
	end
	local function applyEnvironmentSetting()
		token = token + 1
		if awareness:IsEnabled("environment") then
			loop(token)
		else
			jk.State:Set("runtime.environment", nil)
		end
	end
	applyEnvironmentSetting()
	onCleanup(jk.State:Subscribe("settings.awareness", applyEnvironmentSetting))
	onCleanup(function() token = token + 1 end)

	-- ---- shutdown
	local function shutdown()
		for _, cleanup in ipairs(cleanups) do pcall(cleanup) end
		cleanups = {}
	end
	if jk.Runtime and jk.Runtime.OnShutdown then
		pcall(function() jk.Runtime:OnShutdown(shutdown) end)
	end
	jk.AwarenessShutdown = shutdown
	return awareness
end

return Wiring
