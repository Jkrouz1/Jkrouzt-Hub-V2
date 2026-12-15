-- Features/Universal/Aimbot: V3 aimbot. Two modules share Core/AimEngine:
--   Aimbot        PC / Desktop: FOV follows the cursor (or the crosshair), key activation.
--   AimbotMobile  Mobile: fixed FOV on the crosshair with its own size and offset, on-screen button / toggle activation.
-- Both support Natural mode, smoothing, prediction, silent aim with game-wide auto-detect, auto fire, body rotate and auto evade.
-- V4 added entity (NPC) targeting alongside players (reuses the same selector format as Hitbox/ESP), a local-only target
-- highlight, and a hooking-consent gate so silent aim's metamethod hooks are never installed without an explicit opt-in.
-- V5 adds a selectable Aim mechanism: Camera (direct CFrame, like a simple screen-based aimbot), Camera (force /
-- persistent, for games whose own camera fights back) and Mouse input injection (simulates mouse movement instead of
-- touching the camera, for games that steer the camera from their own internal angle state). Auto climbs this ladder
-- only as far as a given game needs.
-- This module does not implement ESP or tracers.
local ctx = ...
local AimEngine = ctx.Require("Core/AimEngine")
local jkRef -- set by each module Init; lets UI callbacks reach the running engine

local AIM_PARTS = {
	{ Label = "Head", Value = "Head" }, { Label = "Upper torso", Value = "UpperTorso" }, { Label = "Root", Value = "HumanoidRootPart" },
	{ Label = "Torso (R6)", Value = "Torso" }, { Label = "Closest to crosshair", Value = "Closest" },
}
local AIM_MODES = {
	{ Label = "Camera (visible)", Value = "Camera" }, { Label = "Silent", Value = "Silent" }, { Label = "Camera + Silent", Value = "Both" },
}
local PRIORITIES = {
	{ Label = "Closest to crosshair", Value = "Cursor" }, { Label = "Closest distance", Value = "Distance" }, { Label = "Lowest health", Value = "Health" },
}
local SILENT_METHODS = {
	{ Label = "Auto detect", Value = "Auto" }, { Label = "Remotes only", Value = "Remote" },
	{ Label = "Raycast only", Value = "Raycast" }, { Label = "Mouse (Hit/Target)", Value = "Mouse" },
}
local FIRE_METHODS = {
	{ Label = "Auto detect", Value = "Auto" }, { Label = "Equipped tool", Value = "Tool" },
	{ Label = "Detected fire button", Value = "Button" }, { Label = "Virtual click", Value = "Click" },
}
local PC_MODES = {
	{ Label = "Hold key", Value = "Hold" }, { Label = "Toggle key", Value = "Toggle" }, { Label = "Always on", Value = "Always" },
}
local MOBILE_MODES = {
	{ Label = "Hold button", Value = "Hold" }, { Label = "Toggle button", Value = "Toggle" }, { Label = "Always on", Value = "Always" },
}
local ACTIVATION_KEYS = {
	{ Label = "Mouse Button 2", Value = "MouseButton2" }, { Label = "Mouse Button 1", Value = "MouseButton1" },
	{ Label = "Left Alt", Value = "LeftAlt" }, { Label = "Left Shift", Value = "LeftShift" },
	{ Label = "Q", Value = "Q" }, { Label = "E", Value = "E" }, { Label = "F", Value = "F" }, { Label = "R", Value = "R" }, { Label = "T", Value = "T" },
}
local DASH_KEYS = {
	{ Label = "None", Value = "None" }, { Label = "Q", Value = "Q" }, { Label = "E", Value = "E" }, { Label = "C", Value = "C" },
	{ Label = "X", Value = "X" }, { Label = "Z", Value = "Z" }, { Label = "V", Value = "V" },
}
local FOV_FOLLOW = { { Label = "Cursor", Value = "Cursor" }, { Label = "Crosshair (fixed)", Value = "Crosshair" } }
local AIM_FEEL_PRESETS = {
	Instant  = { naturalMode = false, natural = 0,    smoothing = 0,    prediction = 0,    autoPing = false },
	Balanced = { naturalMode = true,  natural = 0.35, smoothing = 0.1,  prediction = 0,    autoPing = true },
	Stealth  = { naturalMode = true,  natural = 0.7,  smoothing = 0.22, prediction = 0.08, autoPing = true },
}
local MECHANISMS = {
	{ Label = "Auto (recommended)", Value = "Auto" }, { Label = "Camera (direct)", Value = "Camera" },
	{ Label = "Camera (force / persistent)", Value = "CameraForce" }, { Label = "Mouse input injection", Value = "InputInjection" },
}
local TARGET_TYPES = { { Label = "Players", Value = "Players" }, { Label = "Entities / NPCs", Value = "Entities" }, { Label = "Both", Value = "Both" } }
local MATCH_MODES = { { Label = "Contains", Value = "Contains" }, { Label = "Exact", Value = "Exact" } }

local W = 180
local function slider(prefix, caption, name, value, low, high, step, decimals, suffix)
	return { Caption = caption, Control = "Slider", StatePath = prefix .. "." .. name, Value = value, Minimum = low, Maximum = high, Step = step, Decimals = decimals, Suffix = suffix, Width = W }
end
local function dropdown(prefix, caption, name, value, options)
	return { Caption = caption, Control = "Dropdown", StatePath = prefix .. "." .. name, Value = value, Options = options, Width = W }
end
local function toggle(prefix, caption, name, value)
	return { Caption = caption, Control = "Toggle", StatePath = prefix .. "." .. name, Value = value, Width = 70 }
end
local function textInput(prefix, caption, name, value, placeholder)
	return { Caption = caption, Control = "TextInput", StatePath = prefix .. "." .. name, Value = value, Placeholder = placeholder, Width = W, MaxLength = 200 }
end
local function color(prefix, caption, name, value)
	return { Caption = caption, Control = "ColorPicker", StatePath = prefix .. "." .. name, Value = value, Width = W }
end
local function fold(key, title, controls)
	return { Control = "Group", Collapsible = true, Collapsed = true, Key = key, Title = title, Gap = 6, Width = 200, Controls = controls }
end

local function buildUI(platform)
	local mobile = platform == "Mobile"
	local prefix = mobile and "settings.aimbotMobile" or "settings.aimbot"
	local key = mobile and "aimbotMobile" or "aimbot"
	local function rescan()
		local engine = jkRef and jkRef.AimEngines and jkRef.AimEngines[platform]
		return engine
	end
	local controls = {
		-- Preserve the M7 registry-bound master controls; each platform remains independently OFF by default.
		{ Caption = mobile and "Mobile master switch" or "PC master switch", Control = "Toggle", Name = mobile and "Mobile Aimbot" or "PC Aimbot" },
		dropdown(prefix, mobile and "Activation" or "Activation mode", "activationMode", mobile and "Toggle" or "Hold", mobile and MOBILE_MODES or PC_MODES),
	}
	if not mobile then controls[#controls + 1] = dropdown(prefix, "Activation key", "activationKey", "MouseButton2", ACTIVATION_KEYS) end
	controls[#controls + 1] = dropdown(prefix, "Aim mode", "aimMode", "Camera", AIM_MODES)
	controls[#controls + 1] = dropdown(prefix, "Aim part", "aimPart", "HumanoidRootPart", AIM_PARTS)
	controls[#controls + 1] = dropdown(prefix, "Target priority", "targetPriority", "Cursor", PRIORITIES)
	controls[#controls + 1] = slider(prefix, "Max distance", "maxDistance", 1500, 100, 5000, 100, 0)
	controls[#controls + 1] = toggle(prefix, "Team check", "teamCheck", false)
	controls[#controls + 1] = toggle(prefix, "Wall check", "wallCheck", false)

	local fov = {}
	if not mobile then
		fov[#fov + 1] = dropdown(prefix, "FOV follows", "fovFollow", "Crosshair", FOV_FOLLOW)
		fov[#fov + 1] = { Control = "Box", Title = "Cursor follow", Tone = "Info", Width = 190,
			Text = "Crosshair (fixed) is the safer default: once the camera turns to face a target, the target lands under the fixed circle again next frame. Cursor mode only keeps a lock while you keep your mouse on the target yourself -- as soon as the camera turns to face it, it is no longer under the cursor, so the lock drops a frame later. Best for free-look cameras where you genuinely want to point at targets with the cursor." }
	end
	fov[#fov + 1] = slider(prefix, mobile and "Crosshair FOV radius" or "FOV radius", "fovRadius", mobile and 90 or 120, 20, 500, 5, 0)
	fov[#fov + 1] = slider(prefix, mobile and "FOV offset X" or "Crosshair offset X", "fovOffsetX", 0, -300, 300, 5, 0)
	fov[#fov + 1] = slider(prefix, mobile and "FOV offset Y" or "Crosshair offset Y", "fovOffsetY", 0, -300, 300, 5, 0)
	fov[#fov + 1] = slider(prefix, "Ring thickness", "fovThickness", 1.5, 0.5, 6, 0.5, 1)
	fov[#fov + 1] = slider(prefix, "Ring opacity", "fovOpacity", 0.9, 0.1, 1, 0.05, 2)
	fov[#fov + 1] = toggle(prefix, "Show FOV", "showFov", true)
	fov[#fov + 1] = toggle(prefix, "Crosshair dot", "showCrosshair", mobile)
	controls[#controls + 1] = fold(key .. "_fov", mobile and "Fixed crosshair FOV" or "Field of view", fov)

	if mobile then
		controls[#controls + 1] = fold(key .. "_buttons", "On-screen buttons", {
			slider(prefix, "Button size", "buttonSize", 72, 44, 120, 2, 0),
			slider(prefix, "Button opacity", "buttonOpacity", 0.8, 0.2, 1, 0.05, 2),
			slider(prefix, "Aim button X", "buttonX", 0.86, 0, 1, 0.01, 2),
			slider(prefix, "Aim button Y", "buttonY", 0.56, 0, 1, 0.01, 2),
			toggle(prefix, "Dash button", "dashButton", true),
			slider(prefix, "Dash button X", "dashX", 0.74, 0, 1, 0.01, 2),
			slider(prefix, "Dash button Y", "dashY", 0.74, 0, 1, 0.01, 2),
		})
	end

	controls[#controls + 1] = fold(key .. "_feel", "Aim feel and prediction", {
		{
			Caption = "Preset", Control = "Dropdown", StatePath = prefix .. ".aimFeelPreset", Value = "Instant", Width = W,
			Options = { { Label = "Instant", Value = "Instant" }, { Label = "Balanced", Value = "Balanced" }, { Label = "Stealth", Value = "Stealth" } },
			OnChanged = function(value)
				local engine = rescan()
				if not engine then return end
				local preset = AIM_FEEL_PRESETS[value]
				if not preset then return end
				for name, presetValue in pairs(preset) do engine.Jk.State:Set(prefix .. "." .. name, presetValue) end
			end,
		},
		{ Control = "Box", Title = "Presets", Tone = "Info", Width = 190,
			Text = "Instant: locks on immediately, no delay or wander -- the fastest to engage. Balanced: a little delay and wander. Stealth: the most human-looking, also the slowest to engage. Each slider below still overrides on its own; the preset just sets all of them together." },
		toggle(prefix, "Natural mode", "naturalMode", false),
		slider(prefix, "Natural strength", "natural", 0, 0, 1, 0.05, 2),
		slider(prefix, "Smoothing", "smoothing", 0, 0, 0.95, 0.05, 2),
		slider(prefix, "Prediction", "prediction", 0, 0, 0.5, 0.01, 2),
		toggle(prefix, "Add ping lead", "autoPing", false),
		slider(prefix, "Projectile speed (0 = hitscan)", "projectileSpeed", 0, 0, 3000, 25, 0),
		toggle(prefix, "Drop compensation", "dropCompensation", false),
	})

	controls[#controls + 1] = fold(key .. "_silent", "Silent aim and auto-detect", {
		toggle(prefix, "Auto-detect game", "autoDetect", true),
		dropdown(prefix, "Silent method", "silentMethod", "Auto", SILENT_METHODS),
		toggle(prefix, "Silent without key", "silentAlways", false),
		slider(prefix, "Hit chance", "hitChance", 100, 1, 100, 1, 0, "%"),
		{
			Caption = "Detect now", Control = "Button", Label = "SCAN", Width = 80,
			OnClick = function()
				local engine = rescan()
				if engine then engine:Rescan(true) end
			end,
		},
		{ Control = "Box", Title = "How it works", Tone = "Info", Width = 190,
			Text = "Game auto-detect scans remotes and fire buttons, and learns the shoot remote from your own shots. This is separate from the compatibility heuristic scan below. Silent aim requires hookmetamethod/getnamecallmethod support, explicit risk consent, and (if the heuristic finds name matches) a separate risk acknowledgement; selecting Silent alone does not install hooks." },
	})

	controls[#controls + 1] = fold(key .. "_targets", "Targets: players and entities", {
		dropdown(prefix, "Target type", "targetType", "Players", TARGET_TYPES),
		textInput(prefix, "Entity selectors", "entitySelectors", "", "Zombie, model:Workspace.Mobs.Boss"),
		dropdown(prefix, "Entity match", "entityMatch", "Contains", MATCH_MODES),
		{ Control = "Box", Title = "Entity selectors", Tone = "Info", Width = 190,
			Text = "Same format as Hitbox/ESP: a name (matched by Contains/Exact), 'model:Full.Name', or 'player:UserId'. Comma or newline separated. Only used when Target type is Entities or Both." },
	})

	controls[#controls + 1] = fold(key .. "_highlight", "Target highlight", {
		toggle(prefix, "Highlight target", "highlight", true),
		color(prefix, "Fill color", "highlightFillColor", "#FF5A5A"),
		color(prefix, "Outline color", "highlightOutlineColor", "#FFFFFF"),
		slider(prefix, "Fill opacity", "highlightOpacity", 0.55, 0, 1, 0.05, 2),
	})

	controls[#controls + 1] = fold(key .. "_compat", "Compatibility and safety", {
		dropdown(prefix, "Aim mechanism", "aimMechanism", "Auto", MECHANISMS),
		{ Control = "Box", Title = "Aim mechanism", Tone = "Info", Width = 190,
			Text = "Camera (direct): sets the camera every frame, like a simple screen-based aimbot. Force / persistent: the same, timed as late as possible and reapplied on every game loop, for games whose own camera fights back. Mouse input injection: never touches the camera directly; it feeds the game a simulated mouse move instead, for games that recompute their camera from their own stored angle and ignore outside CFrame writes. Auto starts at Camera and climbs this list only as far as it needs to." },
		slider(prefix, "Injection sensitivity (px / rad)", "injectionSensitivity", 2200, 200, 20000, 50, 0),
		slider(prefix, "Injection strength", "injectionStrength", 0.35, 0.05, 1, 0.05, 2),
		slider(prefix, "Injection max step", "injectionMaxDelta", 45, 5, 200, 5, 0, " px"),
		{
			Caption = "Calibrate injection", Control = "Button", Label = "CALIBRATE", Width = 120,
			OnClick = function()
				local engine = rescan()
				if engine then engine:CalibrateInjection() end
			end,
		},
		{ Control = "Box", Title = "Calibrate", Tone = "Info", Width = 190,
			Text = "Sends one small test mouse move and measures how far the camera actually turned, to replace the sensitivity guess above with a measured one. Hold still while it runs." },
		toggle("runtime.aimHooking", "I accept the risk of metamethod hooking (this session)", "consent", false),
		{ Control = "Box", Title = "Hooking risk", Tone = "Warning", Width = 190,
			Text = "Silent aim requires executor support for hookmetamethod/getnamecallmethod. Hook installation also requires this explicit consent. The consent is shared by PC and Mobile. The compatibility heuristic is only a name-based signal; it is not proof and may miss systems or flag unrelated names." },
		{
			Caption = "Compatibility heuristic scan", Control = "Button", Label = "SCAN", Width = 110,
			OnClick = function()
				local engine = rescan()
				if not engine then return end
				engine.Detect:ScanAntiCheat()
				local hits = engine.Detect.AntiCheatHits or {}
				engine:Notify("Compatibility heuristic (name-based): " .. engine.Detect:AntiCheatSummary() .. ". Signals are not proof.", #hits > 0 and "Warn" or "Success")
			end,
		},
		{
			Caption = "Acknowledge risk", Control = "Button", Label = "ACK", Variant = "Danger", Confirm = true, Width = 110,
			OnClick = function()
				local engine = rescan()
				if not engine then return end
				engine.Jk.State:Set("runtime.aimHooking.acknowledged", true)
				engine:ForceInstallHooks()
			end,
		},
		{
			Caption = "Retry hook setup", Control = "Button", Label = "RETRY", Width = 110,
			OnClick = function()
				local engine = rescan()
				if engine then engine:ForceInstallHooks() end
			end,
		},
	})

	controls[#controls + 1] = fold(key .. "_fire", "Auto fire", {
		toggle(prefix, "Auto fire", "autoFire", false),
		dropdown(prefix, "Fire method", "fireMethod", "Auto", FIRE_METHODS),
		slider(prefix, "Fire radius", "fireRadius", 18, 4, 80, 1, 0, " px"),
		slider(prefix, "Fire interval", "fireInterval", 0.12, 0.03, 1.5, 0.01, 2, " s"),
		toggle(prefix, "Visible only", "fireWallCheck", true),
	})

	local move = {
		toggle(prefix, "Body rotate (3rd person)", "bodyRotate", true),
		slider(prefix, "Body turn speed", "bodyTurnSpeed", 14, 2, 40, 1, 0),
		toggle(prefix, "Auto evade", "autoEvade", false),
		toggle(prefix, "Evade on damage", "evadeOnDamage", true),
		toggle(prefix, "Evade when aimed at", "evadeThreat", true),
		slider(prefix, "Threat range", "evadeRange", 45, 10, 200, 5, 0),
		slider(prefix, "Dash power", "dashPower", 70, 20, 200, 5, 0),
		slider(prefix, "Dash time", "dashTime", 0.16, 0.08, 0.4, 0.01, 2, " s"),
		slider(prefix, "Evade cooldown", "evadeCooldown", 1.2, 0.3, 5, 0.1, 1, " s"),
		toggle(prefix, "Hop while dashing", "dashHop", false),
	}
	if not mobile then table.insert(move, 1, dropdown(prefix, "Manual dash key", "dashKey", "None", DASH_KEYS)) end
	controls[#controls + 1] = fold(key .. "_move", "Body rotate and auto evade", move)

	return { Control = "Group", Name = mobile and "Aimbot Mobile settings" or "Aimbot PC settings", Gap = 6, Width = 210, Controls = controls }
end

local function definition(platform)
	local mobile = platform == "Mobile"
	return {
		Name = mobile and "AimbotMobile" or "Aimbot",
		Description = mobile
			and "Mobile: fixed crosshair FOV, on-screen button or toggle, players and entities, highlight, natural aim, gated silent aim, auto fire, auto evade"
			or "PC / Desktop: cursor or crosshair FOV, key activation, players and entities, highlight, natural aim, gated silent aim, compatibility timing, auto fire, auto evade",
		Category = "Combat",
		Type = "Feature",
		DefaultState = false,
		RequiredCapabilities = { "Rendering" },
		UI = buildUI(platform),
		Init = function(env) jkRef = env.Jkrouzt end,
		Start = function(env)
			local engine = AimEngine.new(env, { Platform = platform, Prefix = mobile and "settings.aimbotMobile" or "settings.aimbot" })
			local started = engine:Start()
			if not started then
				error("Aimbot (" .. platform .. ") failed to start; see the feature log for the initialization error.", 0)
			end
		end,
	}
end

return { definition("PC"), definition("Mobile") }
