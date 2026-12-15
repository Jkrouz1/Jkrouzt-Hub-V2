-- Core/AimEngine: shared V3 aimbot engine for the PC / Desktop and Mobile modules.
--
--   targeting    FOV-limited candidates, sticky lock, team / wall checks, aim part, priority
--   aim          frame-rate independent smoothing, velocity prediction (ping + projectile travel), Natural mode
--   silent aim   optional (Camera / Silent / Both); backed by Core/AimDetect auto-detect and hooks
--   auto fire    tool activate, detected GUI fire button, or a virtual click
--   body rotate  turns the character toward the target in third person
--   auto evade   short sideways dash when an enemy aims at the player or damage is taken, aim stays on
--
-- Platform differences live in opts: Platform = "PC" | "Mobile", Prefix = "settings.aimbot" | "settings.aimbotMobile".
-- PC: FOV ring follows the cursor (or the crosshair), key activation. Mobile: FOV ring fixed on the crosshair with its own
-- offset and size, on-screen button activation.
local ctx = ...
local Detect = ctx.Require("Core/AimDetect")
local EntityTargets = ctx.Require("Core/EntityTargets")
local EntityTracker = ctx.Require("Core/EntityTracker")

local Engine = {}
Engine.__index = Engine

local KEY_NAMES = { "Q", "E", "F", "R", "T", "C", "X", "Z", "V" }

local function sameTeam(localPlayer, target)
	if localPlayer.Team ~= nil and target.Team ~= nil then return localPlayer.Team == target.Team end
	if localPlayer.TeamColor ~= nil and target.TeamColor ~= nil then return localPlayer.TeamColor == target.TeamColor end
	return false
end

local function clampNumber(value, low, high, fallback)
	value = tonumber(value)
	if value == nil or value ~= value then value = fallback end
	return math.clamp(value, low, high)
end

local function hexColor(hex, fallback)
	if type(hex) ~= "string" then return fallback end
	local h = hex:gsub("#", "")
	if #h ~= 6 or not h:match("^%x%x%x%x%x%x$") then return fallback end
	return Color3.fromRGB(tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16))
end

local function rotateToward(cf, direction, alpha, maxStep)
	local look = cf.LookVector
	local dot = math.clamp(look:Dot(direction), -1, 1)
	local angle = math.acos(dot)
	if angle < 1e-4 then return cf end
	local step = math.min(angle * alpha, maxStep or math.huge)
	local axis = look:Cross(direction)
	if axis.Magnitude < 1e-6 then return cf end
	local rotated = CFrame.fromAxisAngle(axis.Unit, step):VectorToWorldSpace(look)
	return CFrame.lookAt(cf.Position, cf.Position + rotated)
end

function Engine.new(env, opts)
	if type(env) ~= "table" then error("Aimbot initialization requires an environment table", 0) end
	if type(opts) ~= "table" or (opts.Platform ~= "PC" and opts.Platform ~= "Mobile") then
		error("Aimbot initialization requires opts.Platform (PC or Mobile)", 0)
	end
	if type(opts.Prefix) ~= "string" or opts.Prefix == "" then
		error("Aimbot initialization requires a non-empty settings Prefix", 0)
	end
	local jk = env.Jkrouzt
	if type(jk) ~= "table" then error("Aimbot initialization could not find env.Jkrouzt", 0) end
	if type(jk.Services) ~= "table" then error("Aimbot initialization could not find Jkrouzt.Services", 0) end
	if not jk.State or type(jk.State.Get) ~= "function" then error("Aimbot initialization requires Jkrouzt.State:Get", 0) end
	if not env.Scope or type(env.Scope.Connect) ~= "function" or type(env.Scope.OnCleanup) ~= "function" then
		error("Aimbot initialization requires a valid feature Scope", 0)
	end
	if not env.Log or type(env.Log.Warn) ~= "function" or type(env.Log.Info) ~= "function" then
		error("Aimbot initialization requires a valid logger", 0)
	end
	local services = jk.Services
	local requiredServices = { "Players", "UserInputService", "RunService", "Workspace" }
	for _, serviceName in ipairs(requiredServices) do
		if not services[serviceName] then
			error("Aimbot initialization is missing service: " .. serviceName, 0)
		end
	end
	local self = setmetatable({
		Env = env, Jk = jk, Scope = env.Scope, Log = env.Log,
		Platform = opts.Platform, Prefix = opts.Prefix, Mobile = opts.Platform == "Mobile",
		Players = services.Players, Input = services.UserInputService, RunService = services.RunService, Workspace = services.Workspace,
		Aim = { Active = false, Position = Vector3.zero, Origin = Vector3.zero, Part = nil, Character = nil, Humanoid = nil },
		Held = false, Toggled = false, HeldKey = nil,
		Locked = nil, LockedLostAt = 0, ReactAt = 0, AcquiredAt = 0, Track = nil,
		NextFire = 0, ShotUntil = 0, PointerHeld = false, ShotRoll = true, NextRoll = 0, ToolHeld = false,
		Dash = nil, EvadeReadyAt = 0, LastHealth = nil, ThreatSince = {}, LastDashSide = 1, PendingEvadeAt = nil,
		LocalCharacter = nil, LocalHumanoid = nil, LocalRoot = nil, OrigAutoRotate = nil,
		CharacterState = "NoCharacter", RemovingCharacter = nil,
		Running = false, Stopped = false, RuntimeGeneration = 0, RenderBound = false,
		Ping = 0, NextPing = 0, Seed = math.random() * 1000, Candidates = {}, Subjects = {},
		MechanismLevel = "Camera", MechanismSetting = "Auto", OverrideStreak = 0,
		HookConsent = false, HookBlockedByAntiCheat = false, HookForced = false, HookAttempted = false,
		Highlight = nil, HighlightTarget = nil,
	}, Engine)
	self.LocalPlayer = self.Players.LocalPlayer
	if not self.LocalPlayer or not self.Input or not self.RunService or not self.Workspace then
		error("Aimbot requires Players, UserInputService, RunService and Workspace", 0)
	end
	local ok, mouse = pcall(function() return self.LocalPlayer:GetMouse() end)
	self.Mouse = ok and mouse or nil
	self.Detect = Detect.new(env)
	local okVim, vim = pcall(function() return game:GetService("VirtualInputManager") end)
	self.Vim = okVim and vim or nil
	self.EntityTracker = EntityTracker.new({
		Root = self.Workspace, Players = self.Players, Cap = 24,
		Eligible = function(instance)
			if instance:IsA("Model") then
				local humanoid = instance:FindFirstChildOfClass("Humanoid")
				return humanoid ~= nil and humanoid.Health > 0
			end
			return false
		end,
	})
	self.EntitySelectorsText = nil
	return self
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------
local ENUM_SETTINGS = {
	activationMode = { Hold = true, Toggle = true, Always = true },
	aimMode = { Camera = true, Silent = true, Both = true },
	silentMethod = { Auto = true, Remote = true, Raycast = true, Mouse = true },
	activationKey = { MouseButton1 = true, MouseButton2 = true, LeftAlt = true, LeftShift = true, Q = true, E = true, F = true, R = true, T = true },
	dashKey = { None = true, Q = true, E = true, C = true, X = true, Z = true, V = true },
	fovFollow = { Cursor = true, Crosshair = true },
	targetType = { Players = true, Entities = true, Both = true },
	aimPart = { Head = true, UpperTorso = true, HumanoidRootPart = true, Torso = true, Closest = true },
	targetPriority = { Cursor = true, Distance = true, Health = true },
	fireMethod = { Auto = true, Tool = true, Button = true, Click = true },
	entityMatch = { Contains = true, Exact = true },
	aimMechanism = { Auto = true, Camera = true, CameraForce = true, InputInjection = true },
}

function Engine:Get(name, fallback)
	if type(name) ~= "string" or name == "" then return fallback end
	local ok, value = pcall(function()
		return self.Jk.State:Get(self.Prefix .. "." .. name)
	end)
	if not ok or value == nil then return fallback end

	local allowed = ENUM_SETTINGS[name]
	if allowed then
		if type(value) == "string" and allowed[value] then return value end
		return fallback
	end
	if name == "entitySelectors" then
		if type(value) ~= "string" then return fallback end
		if #value > 2000 then return value:sub(1, 2000) end
		return value
	end
	if name == "highlightFillColor" or name == "highlightOutlineColor" then
		if typeof(value) == "Color3" then return value end
		if type(value) == "string" and #value <= 16 then return value end
		return fallback
	end
	return value
end

function Engine:Number(name, low, high, fallback) return clampNumber(self:Get(name, fallback), low, high, fallback) end
function Engine:Flag(name, fallback) return self:Get(name, fallback) == true end

function Engine:SilentEnabled()
	local mode = self:Get("aimMode", "Camera")
	return mode == "Silent" or mode == "Both"
end
function Engine:SilentMethod() return tostring(self:Get("silentMethod", "Auto")) end
function Engine:LearningEnabled() return self:Flag("autoDetect", true) end
function Engine:HasTool() return self.ToolHeld end
function Engine:InShotWindow()
	if self.ShotRoll == false then return false end
	return self.PointerHeld or os.clock() < self.ShotUntil
end
function Engine:OnLearned(remote)
	if not self.Running or self.Stopped then return end
	local name = remote.Name
	self.Log:Info("Aimbot auto-detect learned shoot remote: %s", name)
end

function Engine:Notify(text, level)
	local ui = self.Jk.UI
	if ui and type(ui.Notify) == "function" then
		pcall(ui.Notify, ui, self.Mobile and "Aimbot Mobile" or "Aimbot", text, level or "Info", 5)
	end
end

-- Keep recurring runtime faults visible without flooding the framework log every frame.
function Engine:_reportError(area, err)
	local now = os.clock()
	self.ErrorCounts = self.ErrorCounts or {}
	self.ErrorLastAt = self.ErrorLastAt or {}
	self.ErrorCounts[area] = (self.ErrorCounts[area] or 0) + 1
	local count = self.ErrorCounts[area]
	local lastAt = self.ErrorLastAt[area] or 0
	if count == 1 or now - lastAt >= 10 then
		self.ErrorLastAt[area] = now
		pcall(function()
			self.Log:Warn("Aimbot %s error (%d occurrences): %s", area, count, tostring(err))
		end)
	end
end

function Engine:_safeCall(area, callback, ...)
	local ok, result = pcall(callback, ...)
	if not ok then
		self:_reportError(area, result)
		return false, result
	end
	return true, result
end

--------------------------------------------------------------------------------
-- Activation
--------------------------------------------------------------------------------
function Engine:ActivationMode()
	local mode = self:Get("activationMode", self.Mobile and "Toggle" or "Hold")
	if mode == "Toggle" or mode == "Always" then return mode end
	return "Hold"
end

function Engine:IsActive()
	local mode = self:ActivationMode()
	return mode == "Always" or (mode == "Toggle" and self.Toggled) or (mode == "Hold" and self.Held)
end

local function matchesKey(input, key)
	if key == "MouseButton1" then return input.UserInputType == Enum.UserInputType.MouseButton1 end
	if key == "MouseButton2" then return input.UserInputType == Enum.UserInputType.MouseButton2 end
	return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown and input.KeyCode.Name == key
end

function Engine:_bindInput()
	local scope, input, jk = self.Scope, self.Input, self.Jk
	scope:Connect(input.InputBegan, function(io, processed)
		if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
			self.PointerHeld = true
			self:_openShot(os.clock(), 0.35)
		end
		if processed or jk.KeybindCaptureActive or input:GetFocusedTextBox() then return end
		if not self.Mobile then
			local key = tostring(self:Get("activationKey", "MouseButton2"))
			if matchesKey(io, key) then
				local mode = self:ActivationMode()
				if mode == "Toggle" then self.Toggled = not self.Toggled
				elseif mode == "Hold" then self.Held, self.HeldKey = true, key end
			end
			local dashKey = tostring(self:Get("dashKey", "None"))
			if dashKey ~= "None" and matchesKey(io, dashKey) then self:DashNow() end
		end
	end)
	scope:Connect(input.InputEnded, function(io)
		if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
			self.PointerHeld = false
		end
		if self.HeldKey and matchesKey(io, self.HeldKey) then self.Held, self.HeldKey = false, nil end
	end)
	scope:Connect(self.LocalPlayer.CharacterRemoving, function(character)
		self.RemovingCharacter = character
		self:_clearCharacterTransientState()
		self.LocalCharacter, self.LocalHumanoid, self.LocalRoot = nil, nil, nil
		self.CharacterState = "NoCharacter"
	end)
	scope:Connect(self.LocalPlayer.CharacterAdded, function()
		self.RemovingCharacter = nil
		self.LocalCharacter, self.LocalHumanoid, self.LocalRoot = nil, nil, nil
		self.CharacterState = "CharacterLoading"
	end)
end

function Engine:_openShot(now, length)
	self.ShotUntil = math.max(self.ShotUntil, now + length)
	if now >= self.NextRoll then
		self.NextRoll = now + 0.3
		local chance = self:Number("hitChance", 1, 100, 100)
		self.ShotRoll = chance >= 100 or math.random() * 100 <= chance
	end
end

--------------------------------------------------------------------------------
-- GUI: FOV ring, crosshair dot, mobile buttons
--------------------------------------------------------------------------------
function Engine:_buildGui()
	-- Repeated Start/build calls must reuse the existing live GUI rather than duplicating it.
	if self.Gui and self.Gui.Parent then return true end
	local jk, scope = self.Jk, self.Scope
	local capability = jk.Capabilities and jk.Capabilities:Get("Rendering")
	if not capability then error("Aimbot requires the Rendering capability", 0) end
	local okParent, parent = capability:Invoke("GetGuiParent")
	if not okParent or not parent then error("Aimbot could not acquire a GUI parent", 0) end
	local gui = scope:Instance(Instance.new("ScreenGui"))
	gui.Name = self.Mobile and "JkrouztAimbotMobile" or "JkrouztAimbotFOV"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 80
	gui.Parent = parent
	self.Gui = gui

	local ring = Instance.new("Frame")
	ring.Name = "FOVRing"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.BackgroundTransparency = 1
	ring.BorderSizePixel = 0
	ring.Visible = false
	ring.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(116, 159, 255)
	stroke.Thickness = 1.5
	stroke.Parent = ring
	self.Ring, self.RingStroke = ring, stroke

	local dot = Instance.new("Frame")
	dot.Name = "CrosshairDot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Size = UDim2.fromOffset(4, 4)
	dot.BackgroundColor3 = Color3.fromRGB(116, 159, 255)
	dot.BorderSizePixel = 0
	dot.Visible = false
	dot.Parent = gui
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot
	self.Dot = dot

	if self.Mobile then
		local function makeButton(name, text)
			local button = Instance.new("TextButton")
			button.Name = name
			button.AnchorPoint = Vector2.new(0.5, 0.5)
			button.AutoButtonColor = false
			button.BackgroundColor3 = Color3.fromRGB(26, 30, 42)
			button.BorderSizePixel = 0
			button.Text = text
			button.TextColor3 = Color3.fromRGB(235, 240, 255)
			button.Font = Enum.Font.GothamBold
			button.TextSize = 13
			button.Visible = false
			button.Parent = gui
			local buttonCorner = Instance.new("UICorner")
			buttonCorner.CornerRadius = UDim.new(1, 0)
			buttonCorner.Parent = button
			local buttonStroke = Instance.new("UIStroke")
			buttonStroke.Color = Color3.fromRGB(116, 159, 255)
			buttonStroke.Thickness = 2
			buttonStroke.Parent = button
			return button, buttonStroke
		end
		self.AimButton, self.AimButtonStroke = makeButton("AimButton", "AIM")
		self.DashButton = makeButton("DashButton", "DASH")
		local function isPress(io) return io.UserInputType == Enum.UserInputType.Touch or io.UserInputType == Enum.UserInputType.MouseButton1 end
		scope:Connect(self.AimButton.InputBegan, function(io)
			if not isPress(io) then return end
			local mode = self:ActivationMode()
			if mode == "Hold" then self.Held = true
			elseif mode == "Toggle" then self.Toggled = not self.Toggled end
		end)
		scope:Connect(self.AimButton.InputEnded, function(io)
			if isPress(io) and self:ActivationMode() == "Hold" then self.Held = false end
		end)
		scope:Connect(self.DashButton.InputBegan, function(io)
			if isPress(io) then self:DashNow() end
		end)
	end
	scope:OnCleanup(function()
		self.Held, self.HeldKey, self.PointerHeld, self.Toggled = false, nil, false, false
		-- Capture this GUI, not self.Gui: if cleanup runs after a later rebuild, it must not destroy
		-- the newer GUI instance.
		pcall(function()
			if gui.Parent then gui:Destroy() end
		end)
		if self.Gui == gui then
			self.Gui, self.Ring, self.RingStroke, self.Dot = nil, nil, nil, nil
			self.AimButton, self.AimButtonStroke, self.DashButton = nil, nil, nil
			self.Highlight, self.HighlightTarget = nil, nil
		end
	end)
	return true
end

function Engine:_guiInset()
	local guiService = self.Jk and self.Jk.Services and self.Jk.Services.GuiService
	if not guiService then return Vector2.zero end
	local ok, topLeft = pcall(function()
			local inset = guiService:GetGuiInset()
			return inset
		end)
	return ok and typeof(topLeft) == "Vector2" and topLeft or Vector2.zero
end

-- Viewport coordinates exclude the Roblox GUI inset; VirtualInputManager coordinates include it.
function Engine:_viewportToScreenPoint(point)
	return point + self:_guiInset()
end

function Engine:_fovCenter(camera)
	local viewport = camera.ViewportSize
	local center = Vector2.new(viewport.X / 2, viewport.Y / 2)
	if self.Mobile then
		return center + Vector2.new(self:Number("fovOffsetX", -300, 300, 0), self:Number("fovOffsetY", -300, 300, 0))
	end
	local follow = self:Get("fovFollow", "Crosshair")
	if follow == "Crosshair" or self.Input.MouseBehavior == Enum.MouseBehavior.LockCenter then
		return center + Vector2.new(self:Number("fovOffsetX", -300, 300, 0), self:Number("fovOffsetY", -300, 300, 0))
	end
	-- GetMouseLocation includes the GUI inset; viewport projection and this IgnoreGuiInset GUI do not.
	return self.Input:GetMouseLocation() - self:_guiInset()
end

function Engine:_drawGui(camera, center, radius, active)
	local ring, stroke, dot = self.Ring, self.RingStroke, self.Dot
	if not self.Gui or not self.Gui.Parent or not ring or not ring.Parent or not stroke or not dot then
		if not self.GuiWarningIssued then
			self.GuiWarningIssued = true
			self.Log:Warn("Aimbot GUI is unavailable; visual indicators are paused until the feature is restarted.")
		end
		return false
	end
	ring.Size = UDim2.fromOffset(radius * 2, radius * 2)
	ring.Position = UDim2.fromOffset(center.X, center.Y)
	ring.Visible = self:Flag("showFov", true)
	stroke.Thickness = self:Number("fovThickness", 0.5, 6, 1.5)
	stroke.Transparency = 1 - self:Number("fovOpacity", 0.1, 1, 0.9)
	local engaged = active and self.Aim.Active
	stroke.Color = engaged and Color3.fromRGB(120, 235, 160) or Color3.fromRGB(116, 159, 255)
	dot.Position = UDim2.fromOffset(center.X, center.Y)
	dot.Visible = ring.Visible and self:Flag("showCrosshair", self.Mobile)
	if self.Mobile then
		local size = self:Number("buttonSize", 44, 120, 72)
		local opacity = self:Number("buttonOpacity", 0.2, 1, 0.8)
		local mode = self:ActivationMode()
		local button = self.AimButton
		button.Size = UDim2.fromOffset(size, size)
		button.Position = UDim2.new(self:Number("buttonX", 0, 1, 0.86), 0, self:Number("buttonY", 0, 1, 0.56), 0)
		button.BackgroundTransparency = 1 - opacity * 0.85
		button.TextTransparency = 1 - opacity
		button.Visible = true
		button.Text = mode == "Always" and "AUTO" or (active and "ON" or "AIM")
		button.TextSize = math.floor(size / 5)
		self.AimButtonStroke.Color = active and Color3.fromRGB(120, 235, 160) or Color3.fromRGB(116, 159, 255)
		self.AimButtonStroke.Transparency = 1 - opacity
		local dash = self.DashButton
		local showDash = self:Flag("dashButton", true)
		dash.Visible = showDash
		if showDash then
			local dashSize = math.floor(size * 0.8)
			dash.Size = UDim2.fromOffset(dashSize, dashSize)
			dash.Position = UDim2.new(self:Number("dashX", 0, 1, 0.74), 0, self:Number("dashY", 0, 1, 0.74), 0)
			dash.BackgroundTransparency = 1 - opacity * 0.85
			dash.TextTransparency = 1 - opacity
			dash.TextSize = math.floor(dashSize / 5)
		end
	end
end

--------------------------------------------------------------------------------
-- Targeting
--------------------------------------------------------------------------------
local PART_CHOICES = {
	Head = { "Head" }, HumanoidRootPart = { "HumanoidRootPart" }, UpperTorso = { "UpperTorso", "Torso" }, Torso = { "Torso", "UpperTorso" },
	Closest = { "Head", "UpperTorso", "Torso", "HumanoidRootPart" },
}

local function findPart(character, names)
	for _, name in ipairs(names) do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then return part end
	end
	return nil
end

function Engine:_visible(camera, part, character)
	local ignored = { self.LocalCharacter, character }
	local ok, obscuring = pcall(camera.GetPartsObscuringTarget, camera, { part.Position }, ignored)
	return ok and type(obscuring) == "table" and #obscuring == 0
end

function Engine:_isCurrentSubject(id, character, humanoid, part)
	if not id or not character or not character:IsA("Model") or character.Parent == nil then return false end
	if not humanoid or not humanoid:IsA("Humanoid") or not humanoid:IsDescendantOf(character) or humanoid.Health <= 0 then return false end
	if part and (not part:IsA("BasePart") or not part:IsDescendantOf(character) or part.Parent == nil) then return false end

	if id:IsA("Player") then
		-- A Player can remain in Players while its old Character is being replaced.
		if id.Parent ~= self.Players or id.Character ~= character then return false end
	elseif id:IsA("Model") then
		if id ~= character then return false end
	else
		return false
	end
	return true
end

function Engine:_candidate(id, character, camera, center, radius, maxDistance, partName, priority, sticky)
	if not character or not character:IsA("Model") or character.Parent == nil then return nil end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not self:_isCurrentSubject(id, character, humanoid) then return nil end
	local best, bestScreen, bestPoint
	for _, name in ipairs(PART_CHOICES[partName] or PART_CHOICES.Head) do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local projected, onScreen = camera:WorldToViewportPoint(part.Position)
			if onScreen and projected.Z > 0 then
				local point = Vector2.new(projected.X, projected.Y)
				local screen = (point - center).Magnitude
				if best == nil or screen < bestScreen then best, bestScreen, bestPoint = part, screen, point end
				if partName ~= "Closest" then break end
			end
		end
	end
	if not best or not self:_isCurrentSubject(id, character, humanoid, best) then return nil end
	local worldDistance = (best.Position - camera.CFrame.Position).Magnitude
	if worldDistance > maxDistance then return nil end
	if bestScreen > radius * (sticky and 1.35 or 1) then return nil end
	local score = bestScreen
	if priority == "Distance" then score = worldDistance
	elseif priority == "Health" then score = humanoid.Health + bestScreen * 0.01 end
	return { Id = id, Character = character, Humanoid = humanoid, Part = best, Score = score, Screen = bestScreen, Point = bestPoint, Distance = worldDistance }
end

-- Players and tracked entities (NPCs / mobs), filtered by the Target type setting.
function Engine:_subjects(teamCheck)
	local list = self.Subjects
	table.clear(list)
	local targetType = tostring(self:Get("targetType", "Players"))
	if targetType ~= "Entities" then
		for _, player in ipairs(self.Players:GetPlayers()) do
			if player ~= self.LocalPlayer and not (teamCheck and sameTeam(self.LocalPlayer, player)) then
				local character = player.Character
				if character then list[#list + 1] = { Id = player, Character = character } end
			end
		end
	end
	if targetType ~= "Players" and self.EntityTracker then
		for instance in pairs(self.EntityTracker.Tracked) do
			local ok, inWorld = pcall(function() return instance:IsDescendantOf(self.Workspace) end)
			if ok and inWorld then list[#list + 1] = { Id = instance, Character = instance } end
		end
	end
	return list
end

function Engine:_acquire(camera, center, radius, now)
	local maxDistance = self:Number("maxDistance", 100, 5000, 1500)
	local teamCheck, wallCheck = self:Flag("teamCheck", false), self:Flag("wallCheck", false)
	local partName = tostring(self:Get("aimPart", "HumanoidRootPart"))
	local priority = tostring(self:Get("targetPriority", "Cursor"))
	if priority == "Cursor" then priority = "Screen" end

	local locked = self.Locked
	if locked and locked.Parent then
		local targetType = tostring(self:Get("targetType", "Players"))
		local isPlayer = locked:IsA("Player")
		local lockedCharacter = isPlayer and locked.Character or locked
		local typeAllowed = (isPlayer and targetType ~= "Entities") or (not isPlayer and targetType ~= "Players")
		local lockedAllowed = typeAllowed and not (teamCheck and isPlayer and sameTeam(self.LocalPlayer, locked))
		local candidate = lockedAllowed and self:_candidate(locked, lockedCharacter, camera, center, radius, maxDistance, partName, priority, true) or nil
		if candidate and (not wallCheck or self:_visible(camera, candidate.Part, candidate.Character)) then
			self.LockedLostAt = 0
			return candidate
		end
		if self.LockedLostAt == 0 then self.LockedLostAt = now end
		-- Grace is only for a still-valid target leaving the FOV briefly. It must never bypass
		-- wall check, team filtering, death, character replacement, or destroyed-part checks.
		local previous = self.LastCandidate
		if not wallCheck and lockedAllowed and now - self.LockedLostAt < 0.18
			and previous and previous.Id == locked
			and self:_isCurrentSubject(locked, previous.Character, previous.Humanoid, previous.Part) then
			return previous
		end
	else
		self.Locked, self.LockedLostAt = nil, 0
	end

	local list = self.Candidates
	table.clear(list)
	for _, subject in ipairs(self:_subjects(teamCheck)) do
		local candidate = self:_candidate(subject.Id, subject.Character, camera, center, radius, maxDistance, partName, priority, false)
		if candidate then list[#list + 1] = candidate end
	end
	table.sort(list, function(a, b) return a.Score < b.Score end)
	for _, candidate in ipairs(list) do
		if not wallCheck or self:_visible(camera, candidate.Part, candidate.Character) then
			self.Locked, self.LockedLostAt = candidate.Id, 0
			self.AcquiredAt = now
			self.ReactAt = now + (0.04 + math.random() * 0.18) * self:Number("natural", 0, 1, 0.5) * (self:Flag("naturalMode", true) and 1 or 0)
			self.Track = nil
			return candidate
		end
	end
	self.Locked, self.LockedLostAt = nil, 0
	return nil
end

--------------------------------------------------------------------------------
-- Prediction and Natural mode
--------------------------------------------------------------------------------
function Engine:_ping(now)
	if now >= self.NextPing then
		self.NextPing = now + 2
		local ok, value = pcall(function()
			return self.Jk.Services.Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
		end)
		self.Ping = ok and tonumber(value) or 0
	end
	return self.Ping / 1000
end

function Engine:_predict(candidate, dt, now)
	local part = candidate.Part
	local track = self.Track
	if not track or track.Part ~= part then
		track = { Part = part, Last = part.Position, Vel = Vector3.zero }
		self.Track = track
	elseif dt > 0 then
		local measured = (part.Position - track.Last) / dt
		if measured.Magnitude < 250 then track.Vel = track.Vel:Lerp(measured, 0.3) else track.Vel = Vector3.zero end
		track.Last = part.Position
	end
	local velocity = track.Vel
	if velocity.Magnitude < 0.05 then velocity = part.AssemblyLinearVelocity end

	local lead = self:Number("prediction", 0, 0.5, 0)
	if self:Flag("autoPing", true) then lead += self:_ping(now) * 0.5 end
	local position = part.Position
	local speed = self:Number("projectileSpeed", 0, 3000, 0)
	if speed > 0 then
		local travel = candidate.Distance / speed
		lead += travel
		if self:Flag("dropCompensation", false) then
			position += Vector3.new(0, 0.5 * self.Workspace.Gravity * travel * travel, 0)
		end
	end
	lead = math.min(lead, 1)
	position += velocity * lead

	-- Natural mode: the point wanders inside the hitbox instead of locking onto one exact spot.
	local natural = self:Flag("naturalMode", true) and self:Number("natural", 0, 1, 0.5) or 0
	if natural > 0 then
		local t = now * 0.9 + self.Seed
		local size = part.Size
		position += Vector3.new(
			math.noise(t, 0.31, 0) * size.X * 0.45,
			math.noise(0.17, t, 0) * size.Y * 0.45,
			math.noise(0, 0.77, t) * size.Z * 0.45
		) * natural
	end
	return position, natural
end

--------------------------------------------------------------------------------
-- Camera aim, body rotation, auto fire
--------------------------------------------------------------------------------
function Engine:_aimCamera(camera, aimPosition, natural, dt, now)
	if now < self.ReactAt then return end
	local origin = camera.CFrame.Position
	local toTarget = aimPosition - origin
	if toTarget.Magnitude < 1e-3 then return end
	local direction = toTarget.Unit
	if natural > 0 then
		local t = now * 1.3 + self.Seed
		local yawError = math.noise(t, 0.5, 2.1) * math.rad(0.7) * natural
		local pitchError = math.noise(1.9, t, 0.3) * math.rad(0.5) * natural
		direction = (CFrame.lookAt(Vector3.zero, direction) * CFrame.Angles(pitchError, yawError, 0)).LookVector
	end
	local smoothing = self:Number("smoothing", 0, 0.95, 0.15)
	local alpha = smoothing <= 0 and 1 or (1 - smoothing ^ (dt * 60))
	local maxStep
	if natural > 0 then
		local ramp = math.clamp((now - self.ReactAt) / (0.05 + 0.3 * natural), 0, 1)
		alpha *= ramp * ramp
		maxStep = math.rad(900 - 740 * natural) * dt
	end
	camera.CFrame = rotateToward(camera.CFrame, direction, math.clamp(alpha, 0, 1), maxStep)
	self.ExpectedLook, self.ExpectCheck, self.LastCameraRef = camera.CFrame.LookVector, true, camera
end

function Engine:_isThirdPerson(camera)
	local character = self.LocalCharacter
	local head = character and character:FindFirstChild("Head")
	if not head then return false end
	return (camera.CFrame.Position - head.Position).Magnitude > 1.6
end

function Engine:_rotateBody(camera, aimPosition, dt, engaged)
	local humanoid, root = self.LocalHumanoid, self.LocalRoot
	if not humanoid or not root then return end
	local want = engaged and self:Flag("bodyRotate", true) and self:_isThirdPerson(camera) and not humanoid.Sit and humanoid.Health > 0
	if want then
		if self.OrigAutoRotate == nil then self.OrigAutoRotate = humanoid.AutoRotate end
		humanoid.AutoRotate = false
		local flat = Vector3.new(aimPosition.X, root.Position.Y, aimPosition.Z)
		if (flat - root.Position).Magnitude > 0.5 then
			local speed = self:Number("bodyTurnSpeed", 2, 40, 14)
			local alpha = 1 - math.exp(-speed * dt)
			root.CFrame = root.CFrame:Lerp(CFrame.lookAt(root.Position, flat), alpha)
		end
	elseif self.OrigAutoRotate ~= nil then
		humanoid.AutoRotate = self.OrigAutoRotate
		self.OrigAutoRotate = nil
	end
end

function Engine:_fire()
	local method = tostring(self:Get("fireMethod", "Auto"))
	local character = self.LocalCharacter
	local now = os.clock()
	self:_openShot(now, 0.4)
	if (method == "Auto" or method == "Tool") and character then
		local tool = character:FindFirstChildOfClass("Tool")
		if tool then
			local ok = pcall(tool.Activate, tool)
			if ok then return true end
		end
	end
	if method == "Auto" or method == "Button" then
		if self.Detect.FireButton and self.Detect:ClickFireButton(self.Vim) then return true end
	end
	if (method == "Auto" or method == "Click") and self.Vim then
		local camera = self.Workspace.CurrentCamera
		if camera then
			local center = self:_viewportToScreenPoint(self:_fovCenter(camera))
			local ok = pcall(function()
				self.Vim:SendMouseButtonEvent(center.X, center.Y, 0, true, game, 0)
				self.Vim:SendMouseButtonEvent(center.X, center.Y, 0, false, game, 0)
			end)
			return ok
		end
	end
	return false
end

function Engine:_autoFire(candidate, camera, now)
	if not self:Flag("autoFire", false) then return end
	if now < self.NextFire or now < self.ReactAt then return end
	local radius = self:Number("fireRadius", 4, 80, 18)
	if candidate.Screen > radius then return end
	if self:Flag("fireWallCheck", true) and not self:_visible(camera, candidate.Part, candidate.Character) then return end
	if not self.Detect.FireButton and not self.ToolHeld and not self.Vim then return end
	local interval = self:Number("fireInterval", 0.03, 1.5, 0.12)
	local natural = self:Flag("naturalMode", true) and self:Number("natural", 0, 1, 0.5) or 0
	self.NextFire = now + interval * (1 + (math.random() - 0.5) * 0.6 * natural) + (self.Aim.Fresh and 0.05 * natural or 0)
	self:_fire()
end

--------------------------------------------------------------------------------
-- Auto evade
--------------------------------------------------------------------------------
function Engine:_rayParams()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { self.LocalCharacter }
	return params
end

function Engine:_sideClear(root, direction, distance)
	local params = self:_rayParams()
	local origin = root.Position
	if self.Workspace:Raycast(origin, direction * (distance + 1.5), params) then return false end
	local landing = origin + direction * distance
	return self.Workspace:Raycast(landing, Vector3.new(0, -14, 0), params) ~= nil
end

function Engine:DashNow(away)
	local root, humanoid = self.LocalRoot, self.LocalHumanoid
	local now = os.clock()
	if not root or not humanoid or humanoid.Health <= 0 or now < self.EvadeReadyAt then return false end
	local power = self:Number("dashPower", 20, 200, 70)
	local duration = self:Number("dashTime", 0.08, 0.4, 0.16)
	local distance = power * duration
	local base = away
	local manual = away == nil
	if manual then
		local move = humanoid.MoveDirection
		if move.Magnitude > 0.1 then
			base = move
		else
			local camera = self.Workspace.CurrentCamera
			base = camera and -camera.CFrame.LookVector or Vector3.new(0, 0, 1)
		end
	end
	base = Vector3.new(base.X, 0, base.Z)
	if base.Magnitude < 0.01 then base = Vector3.new(0, 0, 1) end
	base = base.Unit
	if manual and self:_sideClear(root, base, distance) then
		self.Dash = { Until = now + duration, Velocity = base * power }
		if self:Flag("dashHop", false) then pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.Jumping) end) end
		self.EvadeReadyAt = now + self:Number("evadeCooldown", 0.3, 5, 1.2)
		return true
	end
	local right = Vector3.new(-base.Z, 0, base.X)
	local first = self.LastDashSide * -1
	if math.random() < 0.25 then first = -first end
	local choice
	for _, side in ipairs({ first, -first }) do
		if self:_sideClear(root, right * side, distance) then choice = right * side; self.LastDashSide = side; break end
	end
	if not choice then
		if self:_sideClear(root, base, distance) then choice = base else return false end
	end
	self.Dash = { Until = now + duration, Velocity = choice * power }
	if self:Flag("dashHop", false) then pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.Jumping) end) end
	local cooldown = self:Number("evadeCooldown", 0.3, 5, 1.2)
	self.EvadeReadyAt = now + cooldown * (1 + math.random() * 0.2)
	return true
end

function Engine:_evadeStep(dt)
	local root, humanoid = self.LocalRoot, self.LocalHumanoid
	if not root or not humanoid or humanoid.Health <= 0 then
		self.Dash, self.LastHealth, self.PendingEvadeAt = nil, nil, nil
		table.clear(self.ThreatSince)
		if self.OrigAutoRotate ~= nil and humanoid then
			pcall(function() humanoid.AutoRotate = self.OrigAutoRotate end)
		end
		self.OrigAutoRotate = nil
		return
	end
	local now = os.clock()
	local dash = self.Dash
	if dash then
		if now >= dash.Until then
			self.Dash = nil
		else
			local velocity = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(dash.Velocity.X, velocity.Y, dash.Velocity.Z)
		end
	end
	local health = humanoid.Health
	local damaged = self.LastHealth ~= nil and health < self.LastHealth - 0.5
	self.LastHealth = health
	if not self:Flag("autoEvade", false) then self.PendingEvadeAt = nil; return end
	if self.PendingEvadeAt then
		if now >= self.PendingEvadeAt.At then
			local away = self.PendingEvadeAt.Away
			self.PendingEvadeAt = nil
			self:DashNow(away)
		end
		return
	end
	if now < self.EvadeReadyAt then return end

	local range = self:Number("evadeRange", 10, 200, 45)
	local threatened, awayVector = false, nil
	local seen = {}
	if self:Flag("evadeThreat", true) then
		for _, player in ipairs(self.Players:GetPlayers()) do
			if player ~= self.LocalPlayer and not (self:Flag("teamCheck", false) and sameTeam(self.LocalPlayer, player)) then
				local character = player.Character
				local theirRoot = character and character:FindFirstChild("HumanoidRootPart")
				local theirHumanoid = character and character:FindFirstChildOfClass("Humanoid")
				if theirRoot and theirHumanoid and theirHumanoid.Health > 0 then
					local offset = root.Position - theirRoot.Position
					local distance = offset.Magnitude
					if distance <= range and distance > 1 and character:FindFirstChildOfClass("Tool") then
						seen[player] = true
						if theirRoot.CFrame.LookVector:Dot(offset.Unit) > 0.94 then
							local since = self.ThreatSince[player] or now
							self.ThreatSince[player] = since
							if now - since >= 0.16 then threatened = true; awayVector = offset end
						else
							self.ThreatSince[player] = nil
						end
					end
				end
			end
		end
	end
	for player in pairs(self.ThreatSince) do
		if not seen[player] then self.ThreatSince[player] = nil end
	end
	if (damaged and self:Flag("evadeOnDamage", true)) or threatened then
		local natural = self:Flag("naturalMode", true) and self:Number("natural", 0, 1, 0.5) or 0
		local delay = natural * (0.04 + math.random() * 0.1)
		local camera = self.Workspace.CurrentCamera
		local away = awayVector or (camera and -camera.CFrame.LookVector) or nil
		self.PendingEvadeAt = { At = now + delay, Away = away }
		table.clear(self.ThreatSince)
	end
end

--------------------------------------------------------------------------------
-- Frame step
--------------------------------------------------------------------------------
-- Clear state whose lifetime is tied to one character. User intent (Toggled and settings) deliberately
-- lives outside this reset so Toggle mode remains enabled across death and respawn.
function Engine:_clearCharacterTransientState()
	local oldHumanoid = self.LocalHumanoid
	if oldHumanoid and self.OrigAutoRotate ~= nil then
		pcall(function() oldHumanoid.AutoRotate = self.OrigAutoRotate end)
	end
	self.Held, self.HeldKey = false, nil
	self.PointerHeld, self.ShotUntil, self.NextFire = false, 0, 0
	self.ShotRoll, self.NextRoll = true, 0
	self.Dash, self.LastHealth, self.PendingEvadeAt = nil, nil, nil
	self.Locked, self.LockedLostAt, self.Track = nil, 0, nil
	self.LastCandidate = nil
	self.OrigAutoRotate = nil
	self.EvadeReadyAt = 0
	table.clear(self.ThreatSince)
	self.Aim.Active, self.Aim.Part, self.Aim.Character, self.Aim.Humanoid = false, nil, nil, nil
	self.Aim.Position, self.Aim.Origin = Vector3.zero, Vector3.zero
end

function Engine:_updateLocal()
	local character = self.LocalPlayer.Character
	-- CharacterRemoving can fire just before Player.Character is cleared. Do not reacquire a character
	-- that is already being removed during that small event-ordering window.
	if character and character == self.RemovingCharacter then
		character = nil
	end

	if character ~= self.LocalCharacter then
		self:_clearCharacterTransientState()
		self.LocalCharacter = character
		self.LocalHumanoid, self.LocalRoot = nil, nil
		self.CharacterState = character and "CharacterLoading" or "NoCharacter"
	end

	if not character then
		self.LocalHumanoid, self.LocalRoot, self.ToolHeld = nil, nil, false
		self.CharacterState = "NoCharacter"
		return
	end

	-- Refresh missing or detached references on every update. Character parts can replicate after
	-- CharacterAdded, so a one-time lookup can otherwise leave the engine permanently half-initialized.
	local humanoid = self.LocalHumanoid
	if not humanoid or not humanoid:IsDescendantOf(character) then
		humanoid = character:FindFirstChildOfClass("Humanoid")
		self.LocalHumanoid = humanoid
	end

	local root = self.LocalRoot
	if not root or not root:IsDescendantOf(character) then
		root = character:FindFirstChild("HumanoidRootPart")
		self.LocalRoot = root
	end

	if not humanoid or not root then
		self.CharacterState = "CharacterLoading"
	elseif humanoid.Health <= 0 then
		self.CharacterState = "Dead"
		self.Dash, self.LastHealth, self.PendingEvadeAt = nil, nil, nil
		table.clear(self.ThreatSince)
		if self.OrigAutoRotate ~= nil then
			pcall(function() humanoid.AutoRotate = self.OrigAutoRotate end)
			self.OrigAutoRotate = nil
		end
	else
		self.CharacterState = "Alive"
	end

	self.ToolHeld = character:FindFirstChildOfClass("Tool") ~= nil
end

--------------------------------------------------------------------------------
-- Entities (NPCs / mobs), target highlight, compatibility (camera timing + hooking consent)
--------------------------------------------------------------------------------
function Engine:_syncEntitySelectors()
	local text = tostring(self:Get("entitySelectors", ""))
	local mode = tostring(self:Get("entityMatch", "Contains"))
	local key = text .. "|" .. mode
	if key == self.EntitySelectorsKey then return false end
	self.EntitySelectorsKey = key
	self.EntityTracker:SetTargets(EntityTargets.ParseList(text), mode)
	return true
end

-- Keep the entity registry current from Workspace events. The slower reconciliation
-- pass remains as a backstop for missed events and changes to names/eligibility.
function Engine:_bindEntityTracking(scope)
	local workspace = self.Workspace
	if not workspace or not self.EntityTracker then return false end
	local addedOk, addedErr = pcall(function()
		scope:Connect(workspace.DescendantAdded, function(instance)
			if not self.Running or self.Stopped then return end
			local ok, err = pcall(self.EntityTracker.Consider, self.EntityTracker, instance)
			if not ok then self:_reportError("entity add tracking", err) end
		end)
	end)
	if not addedOk then self:_reportError("entity add connection", addedErr) end

	local removingOk, removingErr = pcall(function()
		scope:Connect(workspace.DescendantRemoving, function(instance)
			if not self.Running or self.Stopped then return end
			local ok, err = pcall(self.EntityTracker.DropSubtree, self.EntityTracker, instance)
			if not ok then self:_reportError("entity removal tracking", err) end
		end)
	end)
	if not removingOk then self:_reportError("entity removal connection", removingErr) end
	return addedOk and removingOk
end

function Engine:_updateHighlight(candidate, active)
	if not self:Flag("highlight", true) then
		if self.Highlight then
			self.Highlight.Enabled = false
			self.Highlight.Adornee = nil
		end
		self.HighlightTarget = nil
		return
	end
	local character = candidate and candidate.Character
	if not character or character.Parent == nil then
		if self.Highlight then self.Highlight.Enabled, self.Highlight.Adornee = false, nil end
		self.HighlightTarget = nil
		return
	end
	if not self.Gui or not self.Gui.Parent then
		self.HighlightTarget = nil
		return
	end
	local highlight = self.Highlight
	if highlight and not highlight.Parent then
		highlight = nil
		self.Highlight = nil
		self.HighlightTarget = nil
	end
	if not highlight then
		highlight = Instance.new("Highlight")
		highlight.Name = "JkrouztAimHighlight"
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		-- Parented to our own Gui (which survives respawns) with Adornee pointing at the target, rather than living
		-- inside the target's own character: that character gets destroyed on respawn and would silently take the
		-- Highlight down with it, leaving it dead until the module restarted.
		highlight.Parent = self.Gui
		self.Scope:Instance(highlight)
		self.Highlight = highlight
	end
	highlight.FillColor = hexColor(self:Get("highlightFillColor"), Color3.fromRGB(255, 90, 90))
	highlight.OutlineColor = hexColor(self:Get("highlightOutlineColor"), Color3.fromRGB(255, 255, 255))
	highlight.FillTransparency = 1 - self:Number("highlightOpacity", 0, 1, 0.55)
	highlight.OutlineTransparency = 0.1
	if self.HighlightTarget ~= character then
		highlight.Adornee = character
		self.HighlightTarget = character
	end
	highlight.Enabled = active ~= false
end

-- Hooking is never attempted unless the person has explicitly opted in (shared, global consent toggle) and, if a
-- name-based compatibility heuristic finds possible monitoring-system indicators, has explicitly acknowledged the risk.
-- The heuristic is not proof and may produce false positives or miss systems. One attempt per Start; no silent retries.
function Engine:_maybeInstallHooks()
	if not self.Running or self.Stopped then return false end
	if self.HookAttempted or not self:SilentEnabled() then return false end
	-- Aim mode "Silent" moves nothing visible by design, so if hooking never ends up installed, NOTHING aims at all
	-- in that mode -- unlike "Both", where camera aim keeps working either way. The warnings below say so plainly.
	local silentOnly = tostring(self:Get("aimMode", "Camera")) == "Silent"
	local fallbackNote = silentOnly
		and "Aim mode is Silent, so nothing will aim until this is resolved (or you switch Aim mode to Camera or Both)."
		or "Camera aim still works."
	if self.Jk.State:Get("runtime.aimHooking.consent") ~= true then
		if not self.ConsentWarned then
			self.ConsentWarned = true
			self:Notify("Silent aim needs the hooking-risk consent toggle (Compatibility & Safety). " .. fallbackNote, "Warn")
		end
		return
	end
	local hits = self.Detect.AntiCheatHits or {}
	if #hits > 0 and self.Jk.State:Get("runtime.aimHooking.acknowledged") ~= true then
		self.HookBlockedByAntiCheat = true
		if not self.AntiCheatWarned then
			self.AntiCheatWarned = true
			self:Notify("Compatibility heuristic found possible monitoring-system name matches (" .. self.Detect:AntiCheatSummary() .. "). This is not proof. Silent aim was NOT installed; acknowledge the risk in Compatibility & Safety for this session to continue. " .. fallbackNote, "Warn")
		end
		return
	end
	self.HookAttempted = true
	local ok, reason = self.Detect:InstallHooks(self, self:SilentMethod() == "Mouse")
	if ok then
		self:Notify("Silent aim hooks installed.", "Success")
	else
		self:Notify("Silent aim unavailable: " .. tostring(reason) .. ". " .. fallbackNote, "Warn")
	end
end

function Engine:ForceInstallHooks()
	if not self.Running or self.Stopped then return false end
	self.HookAttempted = false
	self.HookBlockedByAntiCheat = false
	self:_maybeInstallHooks()
	return true
end

-- Aim mechanism ladder: Camera (direct CFrame) -> CameraForce (very late priority, reapplied on Stepped/Heartbeat too)
-- -> InputInjection (stop touching CFrame; feed the game simulated mouse-move deltas so ITS OWN camera controller,
-- which some FPS games drive from internal yaw/pitch state that ignores external CFrame writes, does the turning).
-- "Auto" starts at Camera and climbs the ladder only as far as it needs to; a forced choice never climbs on its own.
function Engine:_priorityValue(level)
	if level == "CameraForce" then return Enum.RenderPriority.Last.Value + 5000 end
	return Enum.RenderPriority.Camera.Value + 1
end

function Engine:_unbindRenderStep()
	local name = self._renderName
	if not name then
		self.RenderBound = false
		return true
	end
	local ok = pcall(self.RunService.UnbindFromRenderStep, self.RunService, name)
	self.RenderBound = false
	return ok
end

function Engine:_bindRenderStep()
	if not self.Running or self.Stopped then return false end
	local runService, name = self.RunService, self._renderName or ("Jkrouzt" .. self.Platform .. "Aim")
	self._renderName = name
	self:_unbindRenderStep()
	local ok, err = pcall(runService.BindToRenderStep, runService, name, self:_priorityValue(self.MechanismLevel), function(dt)
		if not self.Running or self.Stopped then return end
		local generation = self.RuntimeGeneration
		local success, stepError = pcall(self._step, self, dt)
		if not success and self.Running and not self.Stopped and self.RuntimeGeneration == generation then
			self.StepErrors = (self.StepErrors or 0) + 1
			if self.StepErrors == 1 or self.StepErrors % 300 == 0 then
				self.Log:Warn("Aimbot step error: %s", tostring(stepError))
			end
		end
	end)
	self.RenderBound = ok
	if not ok then
		self.Log:Warn("Aimbot render binding failed: %s", tostring(err))
		return false
	end
	return true
end

-- Reapplies the last aimed direction on Stepped and Heartbeat too (CameraForce only), to contest a game script that
-- writes the camera on a different event than RenderStepped. Cheap: no target search, just the last known direction.
function Engine:_forceReapply()
	if self.MechanismLevel ~= "CameraForce" or not self.Aim.Active then return end
	local camera = self.Workspace.CurrentCamera
	if not camera then return end
	local direction = self.Aim.Position - camera.CFrame.Position
	if direction.Magnitude < 1e-3 then return end
	camera.CFrame = CFrame.lookAt(camera.CFrame.Position, camera.CFrame.Position + direction.Unit)
	self.ExpectedLook, self.ExpectCheck, self.LastCameraRef = camera.CFrame.LookVector, true, camera
end

-- Auto mode: something is overwriting our camera write after we make it (common in FPS games with their own camera
-- controller). After a short, debounced streak of mismatches, climb one rung of the ladder.
function Engine:_checkCameraOverride(camera)
	if self.MechanismLevel == "InputInjection" then self.OverrideStreak, self.ExpectCheck = 0, false; return end
	if camera ~= self.LastCameraRef then self.ExpectCheck = false end
	if self.ExpectCheck then
		-- cos(1.5 deg): a damped/spring camera controller typically nudges the camera only 2-4 deg per frame after our
		-- write, which the previous 0.995 (~5.7 deg) threshold never caught, so the escalation ladder never climbed.
		if camera.CFrame.LookVector:Dot(self.ExpectedLook) < 0.99966 then
			self.OverrideStreak = (self.OverrideStreak or 0) + 1
		else
			self.OverrideStreak = 0
		end
	else
		self.OverrideStreak = 0
	end
	self.ExpectCheck = false
	if self.MechanismSetting ~= "Auto" or (self.OverrideStreak or 0) < 12 then return end
	if self.MechanismLevel == "Camera" then
		self.MechanismLevel = "CameraForce"
		local generation = self.RuntimeGeneration
		task.defer(function()
			if self.Running and not self.Stopped and self.RuntimeGeneration == generation then
				self:_bindRenderStep()
			end
		end)
		self:Notify("This game's camera kept overriding the aim; switched to forced/persistent camera writes.", "Warn")
	elseif self.MechanismLevel == "CameraForce" then
		self.MechanismLevel = "InputInjection"
		local generation = self.RuntimeGeneration
		task.defer(function()
			if self.Running and not self.Stopped and self.RuntimeGeneration == generation then
				self:_bindRenderStep()
			end
		end)
		self:Notify("Even forced camera writes were overridden; switched to mouse input injection. Running Calibrate helps it converge faster.", "Warn")
	end
	self.OverrideStreak = 0
end

-- Input injection: instead of writing Camera.CFrame, feed the game a simulated relative mouse move toward the
-- target, through the same VirtualInputManager path used for auto-fire clicks. A simple proportional controller:
-- it recomputes the remaining angular error every frame from the camera's actual resulting look, so an imprecise
-- sensitivity guess only changes how fast it converges, not whether it does.
function Engine:_injectAim(camera, aimPosition, natural, now)
	if now < self.ReactAt then return end
	local vim = self.Vim
	if not vim then return end
	local origin = camera.CFrame.Position
	local toTarget = aimPosition - origin
	if toTarget.Magnitude < 1e-3 then return end
	local direction = toTarget.Unit
	local yawError = math.asin(math.clamp(direction:Dot(camera.CFrame.RightVector), -1, 1))
	local pitchError = math.asin(math.clamp(direction:Dot(camera.CFrame.UpVector), -1, 1))
	local calib = self.InjectionCalib or self:Number("injectionSensitivity", 200, 20000, 2200)
	local strength = self:Number("injectionStrength", 0.05, 1, 0.35)
	local dx, dy = yawError * calib * strength, -pitchError * calib * strength
	if natural > 0 then
		local t = now * 1.3 + self.Seed
		dx += math.noise(t, 0.5, 2.1) * 1.2 * natural
		dy += math.noise(1.9, t, 0.3) * 1.0 * natural
	end
	local cap = self:Number("injectionMaxDelta", 5, 200, 45)
	dx, dy = math.clamp(dx, -cap, cap), math.clamp(dy, -cap, cap)
	if math.abs(dx) < 0.05 and math.abs(dy) < 0.05 then return end
	local mouseLoc = self.Input:GetMouseLocation()
	pcall(vim.SendMouseMoveEvent, vim, mouseLoc.X + dx, mouseLoc.Y + dy, game)
end

-- One-shot: nudges the mouse a known amount and measures how far the camera actually turned, to replace the guessed
-- pixels-per-radian sensitivity with a measured one. Best run while not actively moving the mouse yourself.
function Engine:CalibrateInjection()
	local vim = self.Vim
	if not vim then self:Notify("Input injection needs VirtualInputManager, unavailable here.", "Warn"); return end
	local camera = self.Workspace.CurrentCamera
	if not camera then return end
	local beforeRight = camera.CFrame.RightVector
	local mouseLoc = self.Input:GetMouseLocation()
	local testPixels = 140
	local ok = pcall(vim.SendMouseMoveEvent, vim, mouseLoc.X + testPixels, mouseLoc.Y, game)
	if not ok then self:Notify("Calibration could not send a test input.", "Warn"); return end
	local generation = self.RuntimeGeneration
	task.defer(function()
		task.wait(0.1)
		if not self.Running or self.Stopped or self.RuntimeGeneration ~= generation then return end
		local afterCamera = self.Workspace.CurrentCamera
		if not afterCamera then return end
		local yawChange = math.asin(math.clamp(afterCamera.CFrame.LookVector:Dot(beforeRight), -1, 1))
		if math.abs(yawChange) > 0.0008 then
			self.InjectionCalib = math.clamp(testPixels / math.abs(yawChange), 200, 20000)
			self:Notify(string.format("Input injection calibrated (~%d px per radian).", math.floor(self.InjectionCalib)), "Success")
		else
			self:Notify("Calibration saw no camera movement. Stand still and try again, or use the manual sensitivity slider.", "Warn")
		end
	end)
end

function Engine:_step(dt)
	local aim = self.Aim
	aim.Active = false
	local camera = self.Workspace.CurrentCamera
	if not camera then
		if self.Ring and self.Ring.Parent then self.Ring.Visible = false end
		if self.Dot and self.Dot.Parent then self.Dot.Visible = false end
		return
	end
	self:_checkCameraOverride(camera)
	local now = os.clock()
	self:_updateLocal()

	local radius = self:Number("fovRadius", 20, 500, 120)
	local center = self:_fovCenter(camera)
	local active = self:IsActive()
	local silentAlways = self:SilentEnabled() and self:Flag("silentAlways", false)
	local alive = self.LocalHumanoid ~= nil and self.LocalHumanoid.Health > 0
	self:_maybeInstallHooks() -- no-op once attempted; gated on consent and, if flagged, explicit compatibility-risk acknowledgement
	if self:Flag("autoDetect", true) and now - self.Detect.LastScan > 25 and not self.Detect.Scanning then
		self.Detect:Scan()
	end
	if tostring(self:Get("targetType", "Players")) ~= "Players" and now >= (self.NextEntitySync or 0) then
		self.NextEntitySync = now + 1.5
		-- SetTargets already reconciles on selector changes; avoid immediately scanning twice.
		if not self:_syncEntitySelectors() then
			self.EntityTracker:Rescan()
		end
	end

	local candidate
	if alive and (active or silentAlways) then candidate = self:_acquire(camera, center, radius, now) end
	local engaged = false
	if candidate then
		self.LastCandidate = candidate
		local position, natural = self:_predict(candidate, dt, now)
		local fresh = self.AcquiredAt == now
		aim.Position, aim.Part, aim.Character, aim.Humanoid = position, candidate.Part, candidate.Character, candidate.Humanoid
		aim.Origin = camera.CFrame.Position
		aim.Fresh = fresh
		aim.Active = now >= self.ReactAt
		engaged = true
		local mode = tostring(self:Get("aimMode", "Camera"))
		if active and (mode == "Camera" or mode == "Both") then
			if self.MechanismLevel == "InputInjection" then
				self:_injectAim(camera, position, natural, now)
			else
				self:_aimCamera(camera, position, natural, dt, now)
			end
		end
		if active then
			self:_rotateBody(camera, position, dt, true)
			self:_autoFire(candidate, camera, now)
		end
	else
		self.LastCandidate = nil
		self:_rotateBody(camera, camera.CFrame.Position + camera.CFrame.LookVector * 10, dt, false)
	end
	self:_updateHighlight(candidate, active)
	self:_drawGui(camera, center, radius, active and engaged)
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------
function Engine:Rescan(announce, after)
	local generation = self.RuntimeGeneration
	return self.Detect:Scan(function(remotes, hasButton)
		-- Scans may finish asynchronously. Ignore completion if this engine was stopped or replaced.
		if not self.Running or self.Stopped or self.RuntimeGeneration ~= generation then return end
		if announce then self:Notify("Auto-detect: " .. self.Detect:Summary(), (remotes > 0 or hasButton) and "Success" or "Warn") end
		if after then after() end
	end)
end

function Engine:Start()
	if self.Running then return true end
	if self.Stopped then
		self.Log:Warn("Aimbot instance cannot be restarted after its scope has been cleaned up; create a new engine instance.")
		return false
	end

	local jk = self.Jk
	jk.AimEngines = jk.AimEngines or {}
	local existing = jk.AimEngines[self.Platform]
	if existing and existing ~= self and existing.Running and not existing.Stopped then
		self.Log:Warn("Aimbot (%s) is already running; refusing to create duplicate input/render connections.", self.Platform)
		return false
	end

	self.Running = true
	self.RuntimeGeneration += 1
	jk.AimEngines[self.Platform] = self
	local scope, runService = self.Scope, self.RunService
	-- Event-driven tracking handles normal additions/removals; periodic Rescan remains
	-- the reconciliation backstop. Scope owns both connections across Stop/cleanup.
	self:_bindEntityTracking(scope)
	scope:OnCleanup(function()
		if jk.AimEngines and jk.AimEngines[self.Platform] == self then
			jk.AimEngines[self.Platform] = nil
		end
	end)
	scope:OnCleanup(function()
		-- Invalidate any task.defer/task.wait continuation that outlived this scope.
		self.Running, self.Stopped = false, true
		self.RuntimeGeneration += 1
		self:_unbindRenderStep()
		self:_clearCharacterTransientState()
		self.PointerHeld, self.ToolHeld = false, false
		self.ShotUntil, self.NextFire, self.NextRoll = 0, 0, 0
		self.LastCandidate, self.HighlightTarget = nil, nil
		self.GuiWarningIssued = false
		self.ExpectCheck, self.OverrideStreak = false, 0
		if self.Highlight then
			pcall(function() self.Highlight.Enabled = false; self.Highlight.Adornee = nil end)
		end
		self.LocalCharacter, self.LocalHumanoid, self.LocalRoot = nil, nil, nil
		self.CharacterState = "NoCharacter"
	end)
	local guiOk, guiErr = pcall(self._buildGui, self)
	if not guiOk then
		self:_reportError("GUI initialization", guiErr)
	end

	local inputOk, inputErr = pcall(self._bindInput, self)
	if not inputOk then
		self:_reportError("input initialization", inputErr)
		scope:Cleanup()
		return false
	end

	self.MechanismSetting = tostring(self:Get("aimMechanism", "Auto"))
	self.MechanismLevel = self.MechanismSetting == "Auto" and "Camera" or self.MechanismSetting
	if not self:_bindRenderStep() then
		scope:Cleanup()
		return false
	end
	local heartbeatOk, heartbeatErr = pcall(function()
		scope:Connect(runService.Heartbeat, function(dt)
			if not self.Running or self.Stopped then return end
			self:_safeCall("Heartbeat/evade", self._evadeStep, self, dt)
			self:_safeCall("Heartbeat/camera", self._forceReapply, self)
		end)
	end)
	if not heartbeatOk then
		self:_reportError("Heartbeat connection", heartbeatErr)
		scope:Cleanup()
		return false
	end

	local steppedOk, steppedErr = pcall(function()
		scope:Connect(runService.Stepped, function()
			if not self.Running or self.Stopped then return end
			self:_safeCall("Stepped/camera", self._forceReapply, self)
		end)
	end)
	if not steppedOk then
		self:_reportError("Stepped connection", steppedErr)
		scope:Cleanup()
		return false
	end

	if self:Flag("autoDetect", true) then
		local scanOk, scanErr = pcall(self.Rescan, self, true, function()
			if self.Running and not self.Stopped then
				self:_safeCall("post-scan initialization", self._maybeInstallHooks, self)
			end
		end)
		if not scanOk then self:_reportError("initial scan", scanErr) end
	elseif self:SilentEnabled() then
		self:_safeCall("optional initialization", self._maybeInstallHooks, self)
	end
	self.Log:Info(
		"Aimbot (%s) V5 started; mode: %s; aim mode: %s; mechanism: %s",
		self.Platform, self:ActivationMode(), tostring(self:Get("aimMode", "Camera")), self.MechanismLevel
	)
	return true
end

Engine.KEY_NAMES = KEY_NAMES
return Engine
