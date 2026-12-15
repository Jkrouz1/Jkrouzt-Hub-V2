--!nocheck
-- Jkrouzt Intro (final) - Delta / Android
-- Layered frame ring: the visible frame is never modified, upcoming frames are
-- pre-assigned to hidden layers, and a late frame is HELD instead of blanked.

local ctx = ...
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CFG = {
	dir = "Jkrouzt/Assets/IntroFrames",
	pattern = "frame_%03d.png",
	count = 88,
	fps = 12,
	layers = 6,          -- lookahead window = layers - 1 frames
	refAhead = 24,       -- how far ahead getcustomasset refs are created
	settle = 0.15,       -- seconds a frame sits under the visible one before it is "ready"
	primeTimeout = 3,
	stallTimeout = 2,
	maxRefFails = 6,
	failsafe = 15,       -- hard cap: overlay is force-removed after this many seconds
	fade = 0.6,
	skipOnTap = true,
	debug = false,

	-- Called right after the intro GUI is created: start loading the hub here.
	onStart = function(player) end,

	-- Called after the fade-out finished and the intro GUI is destroyed.
	-- reason: "done" | "skipped" | "stopped" | "prime_timeout" | "stall" | "assets"
	onEnded = function(reason) end,
}

-- Loader-owned callbacks are injected before this module executes. Only configuration hooks
-- are overridden; the stable frame scheduler and layered playback implementation stay intact.
if type(ctx) == "table" and type(ctx.IntroConfig) == "table" then
    for key, value in pairs(ctx.IntroConfig) do
        if CFG[key] ~= nil then CFG[key] = value end
    end
end

local function guiParent()
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h then return h end
	return Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function playIntro(cfg)
	local COUNT, FPS = cfg.count, cfg.fps
	local L = math.max(3, cfg.layers)
	local parent = guiParent()

	-- Double-run guard
	local old = parent:FindFirstChild("JkrouztIntro")
	if old then old:Destroy() end

	local stats = { shown = 0, holds = 0, skipped = 0, refFails = 0, prime = 0 }
	local refs = {}
	local shown, top = 0, nil
	local started, done = false, false
	local startT, lastAdvance = 0, 0
	local conn, controller

	-- GUI -------------------------------------------------------------
	local gui = Instance.new("ScreenGui")
	gui.Name = "JkrouztIntro"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10000
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local cover = Instance.new("Frame")
	cover.Name = "Cover"
	cover.Size = UDim2.fromScale(1, 1)
	cover.BackgroundColor3 = Color3.new(0, 0, 0)
	cover.BorderSizePixel = 0
	cover.Active = true
	cover.Parent = gui

	local stage = Instance.new("Frame")
	stage.Name = "Stage"
	stage.AnchorPoint = Vector2.new(0.5, 0.5)
	stage.Position = UDim2.fromScale(0.5, 0.5)
	stage.Size = UDim2.fromScale(0.7, 0.7)
	stage.BackgroundTransparency = 1
	stage.Parent = cover
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.AspectType = Enum.AspectType.FitWithinMaxSize
	ar.Parent = stage

	local layers = {}
	for k = 1, L do
		local im = Instance.new("ImageLabel")
		im.Name = "Layer" .. k
		im.Size = UDim2.fromScale(1, 1)
		im.BackgroundTransparency = 1 -- failure mode = stale frame, never black
		im.BorderSizePixel = 0
		im.ZIndex = 1
		im.Image = ""
		im.Parent = stage
		layers[k] = { label = im, frame = 0, t = 0 }
	end
	gui.Parent = parent

	local function layerOf(f) return layers[((f - 1) % L) + 1] end

	-- Reference worker ----------------------------------------------------
	local function framePath(i) return cfg.dir .. "/" .. cfg.pattern:format(i) end
	task.spawn(function()
		local i = 1
		while not done and i <= COUNT do
			if i <= shown + cfg.refAhead + 1 then
				local ok, res = pcall(getcustomasset, framePath(i))
				if ok and type(res) == "string" and res ~= "" then
					refs[i] = res
				else
					stats.refFails += 1
				end
				i += 1
				if i > L then task.wait() end
			else
				task.wait(0.05)
			end
		end
	end)

	-- Frame logic -------------------------------------------------------
	local function feed()
		local hi = math.min(COUNT, shown + L - 1)
		for f = shown + 1, hi do
			local ly = layerOf(f)
			if ly.frame ~= f and refs[f] then
				ly.frame = f
				ly.label.Image = refs[f]
				ly.t = os.clock()
			end
		end
	end

	local function ready(f)
		local ly = layerOf(f)
		return ly.frame == f and (os.clock() - ly.t) >= cfg.settle
	end

	local function show(f)
		local new = layerOf(f)
		if top and top ~= new then top.label.ZIndex = 1 end
		new.label.ZIndex = 2
		top = new
		stats.shown += 1
		shown = f
		lastAdvance = os.clock()
	end

	-- Finish: stop playback, fade out, destroy, notify ---------------------------
	local ended = false
	local function teardown(reason)
		if ended then return end
		ended = true
		if cfg.debug then
			print(("[intro] %s | shown=%d holds=%d skipped=%d refFails=%d prime=%.3fs"):format(
				reason, stats.shown, stats.holds, stats.skipped, stats.refFails, stats.prime))
		end
		cover.Active = false -- never block input past this point
		local function finalize()
			if gui.Parent then gui:Destroy() end
			if cfg.onEnded then task.spawn(cfg.onEnded, reason) end
		end
		if reason == "done" or reason == "skipped" then
			local info = TweenInfo.new(cfg.fade, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			for _, d in ipairs(stage:GetChildren()) do
				if d:IsA("ImageLabel") then
					TweenService:Create(d, info, { ImageTransparency = 1 }):Play()
				end
			end
			local tw = TweenService:Create(cover, info, { BackgroundTransparency = 1 })
			tw.Completed:Once(finalize)
			tw:Play()
		else
			finalize()
		end
	end

	local function finish(reason)
		if done then return end
		done = true
		if conn then conn:Disconnect() end
		teardown(reason)
	end

	-- Render loop ------------------------------------------------------------
	local t0 = os.clock()
	lastAdvance = t0
	conn = RunService.RenderStepped:Connect(function()
		if done then return end
		local now = os.clock()
		feed()

		if stats.refFails > cfg.maxRefFails then return finish("assets") end

		if not started then
			if ready(1) then
				show(1)
				started, startT = true, now
				stats.prime = now - t0
			elseif now - t0 > cfg.primeTimeout then
				finish("prime_timeout")
			end
			return
		end

		local want = math.min(COUNT, math.floor((now - startT) * FPS) + 1)
		if want > shown then
			local pick
			for f = want, shown + 1, -1 do
				if ready(f) then pick = f break end
			end
			if pick then
				stats.skipped += pick - shown - 1
				show(pick)
			else
				stats.holds += 1 -- nothing ready: hold the current frame
			end
		end

		if shown >= COUNT and now - startT >= COUNT / FPS then
			finish("done")
		elseif now - lastAdvance > cfg.stallTimeout then
			finish("stall")
		end
	end)

	-- Tap to skip -------------------------------------------------------------
	if cfg.skipOnTap then
		cover.InputBegan:Connect(function(input)
			local t = input.UserInputType
			if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
				finish("skipped")
			end
		end)
	end

	controller = {
		Gui = gui, Cover = cover, Stage = stage, Stats = stats,
		Skip = function() finish("skipped") end,
		Destroy = function()
			done = true
			if conn then conn:Disconnect() end
			ended = true
			cover.Active = false
			if gui.Parent then gui:Destroy() end
		end,
	}

	-- Hard failsafe: the overlay can never outlive this many seconds
	task.delay(cfg.failsafe, function()
		if gui.Parent then
			controller.Destroy()
			if cfg.onEnded then task.spawn(cfg.onEnded, "failsafe") end
		end
	end)

	if cfg.onStart then task.spawn(cfg.onStart, controller) end
	return controller
end

local ok, intro = pcall(playIntro, CFG)
if not ok then
	warn("[intro] failed:", intro)
	pcall(function()
		local old = guiParent():FindFirstChild("JkrouztIntro")
		if old then old:Destroy() end
	end)
	if CFG.onEnded then task.spawn(CFG.onEnded, "error") end
	return nil
end
return intro
