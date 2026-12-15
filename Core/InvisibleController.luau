-- Core/InvisibleController: Jkrouzt's own local invisibility controller (feature-scoped, self-contained).
-- It owns everything it touches: character transparency, the transient hide step and the camera offset.
-- It has no GUI, no remote code, no global hooks and does not change any other player or feature.
--
-- IMPORTANT: this uses a transient client-root displacement technique. It is experimental,
-- game-dependent, and not guaranteed to replicate as server-wide invisibility. The hide step moves
-- the root, so it is refused while Flight, AntiVoid or AntiFling is running (MOVEMENT_GUARD below).
-- Validate in a private test place with a second client.
--
-- Lifecycle (V2.1.8 fix pass):
--   * Respawn re-arms the controller on the new character instead of silently going inert while the
--     feature toggle still reads ON.
--   * Sitting or dying pauses the hide step; it resumes by itself when the character is free again.
--   * Disable restores the exact pre-hide pose; it no longer pushes the character 0.3 stud lower.
--   * The hidden offset is applied in the root's local space so the matching CameraOffset always
--     cancels it exactly, even when the character is tilted.
local Controller = {}
Controller.__index = Controller

local MOVEMENT_CONFLICTS = { "Flight", "AntiVoid", "AntiFling" }
local MOVEMENT_GUARD = true -- false removes the interlock with the movement features above
local HIDDEN_OFFSET = CFrame.new(0, -200000, 0) -- local space of the root (pairs with CAMERA_OFFSET)
local CAMERA_OFFSET = Vector3.new(0, 200000, 0)
local ENTRY_OFFSET = CFrame.new(0, -0.3, 0)
local TELEPORT_GUARD = 1000
local REARM_TIMEOUT = 8 -- seconds to wait for the respawned character to finish loading

local function spawnTask(callback, ...)
	local scheduler = task
	if scheduler and type(scheduler.spawn) == "function" then
		return scheduler.spawn(callback, ...)
	end
	return callback(...)
end

local function safeCall(callback, ...)
	if type(callback) ~= "function" then return false end
	return pcall(callback, ...)
end

local function isVisual(instance)
	return instance and (instance:IsA("BasePart") or instance:IsA("Decal") or instance:IsA("Texture"))
end

function Controller.new(env)
	local jk = env and env.Jkrouzt
	local services = jk and jk.Services or {}
	local player = services.Players and services.Players.LocalPlayer
	if not player then error("Invisible requires Players.LocalPlayer", 0) end
	local run = services.RunService
	if not run or not run.Heartbeat or not run.RenderStepped then
		error("Invisible requires RunService Heartbeat and RenderStepped", 0)
	end

	return setmetatable({
		Jkrouzt = jk,
		Player = player,
		RunService = run,
		State = "OFF",
		Active = false,
		Destroyed = false,
		Character = nil,
		Humanoid = nil,
		Root = nil,
		Transparency = setmetatable({}, { __mode = "k" }),
		Connections = {},
		CharacterConnection = nil,
		DescendantConnection = nil,
		HeartbeatConnection = nil,
		HideInProgress = false,
		Paused = false,
		Rearming = false,
		RearmToken = 0,
		PendingRestore = nil,
		LastError = nil,
	}, Controller)
end

function Controller:_notify(title, message, kind)
	local ui = self.Jkrouzt and self.Jkrouzt.UI
	if ui and type(ui.Notify) == "function" then
		pcall(ui.Notify, ui, title, message, kind or "Warning", 4)
	end
end

-- Keeps the UI toggle honest: when the controller has to stop on its own, switch the feature off too.
function Controller:_syncToggleOff()
	local state = self.Jkrouzt and self.Jkrouzt.State
	if state and type(state.Set) == "function" then
		pcall(state.Set, state, "modules.Invisible.enabled", false)
	end
end

function Controller:_movementConflict()
	if not MOVEMENT_GUARD then return nil end
	local state = self.Jkrouzt and self.Jkrouzt.State
	if not state or type(state.Get) ~= "function" then return nil end
	for _, name in ipairs(MOVEMENT_CONFLICTS) do
		local ok, enabled = pcall(state.Get, state, "modules." .. name .. ".enabled")
		if ok and enabled == true then return name end
	end
	return nil
end

-- A seated, dead or unloaded character must not be yanked around by the hide step.
function Controller:_canHide()
	local humanoid = self.Humanoid
	if not humanoid or not humanoid.Parent then return false end
	if humanoid.Health <= 0 then return false end
	if humanoid.Sit or humanoid.SeatPart then return false end
	return true
end

function Controller:_trackVisual(instance)
	if not self.Active or not isVisual(instance) then return end
	local ok, transparency = pcall(function() return instance.Transparency end)
	if not ok or type(transparency) ~= "number" or transparency ~= 0 then return end
	if self.Transparency[instance] == nil then
		self.Transparency[instance] = transparency
	end
	pcall(function() instance.Transparency = 0.5 end)
end

function Controller:_restoreVisuals()
	for instance, transparency in pairs(self.Transparency) do
		if instance and instance.Parent then
			pcall(function() instance.Transparency = transparency end)
		end
		self.Transparency[instance] = nil
	end
end

function Controller:_restorePending()
	local pending = self.PendingRestore
	if not pending then return end
	self.PendingRestore = nil
	local root, humanoid = pending.Root, pending.Humanoid
	if root and root.Parent then
		pcall(function()
			local current = root.CFrame
			if (current.Position - pending.HiddenCFrame.Position).Magnitude <= TELEPORT_GUARD then
				root.CFrame = pending.OriginalCFrame
			end
			local velocity = root.AssemblyLinearVelocity
			if velocity.Magnitude <= 0 then root.AssemblyLinearVelocity = pending.LinearVelocity end
			root.AssemblyAngularVelocity = pending.AngularVelocity
		end)
	end
	if humanoid and humanoid.Parent then
		pcall(function() humanoid.CameraOffset = pending.CameraOffset end)
	end
	pending.Cancelled = true
end

function Controller:_hideStep()
	if not self.Active or self.HideInProgress then return end
	local root, humanoid = self.Root, self.Humanoid
	if not (root and root.Parent and humanoid and humanoid.Parent) then return end
	if not self:_canHide() then
		self.Paused = true
		return
	end
	self.Paused = false

	self.HideInProgress = true
	local originalCFrame, cameraOffset, linear, angular
	local hiddenCFrame
	local ok, err = xpcall(function()
		originalCFrame = root.CFrame
		cameraOffset = humanoid.CameraOffset
		linear = root.AssemblyLinearVelocity
		angular = root.AssemblyAngularVelocity
		hiddenCFrame = originalCFrame * HIDDEN_OFFSET
		local pending = {
			Root = root, Humanoid = humanoid,
			OriginalCFrame = originalCFrame, HiddenCFrame = hiddenCFrame,
			CameraOffset = cameraOffset, LinearVelocity = linear, AngularVelocity = angular,
			Cancelled = false,
		}
		self.PendingRestore = pending
		root.CFrame = hiddenCFrame
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		humanoid.CameraOffset = cameraOffset + CAMERA_OFFSET
		self.RunService.RenderStepped:Wait()

		if not pending.Cancelled and self.Active and root.Parent then
			local postWait = root.CFrame
			if (postWait.Position - hiddenCFrame.Position).Magnitude <= TELEPORT_GUARD then
				root.CFrame = originalCFrame
			end
			local postVelocity = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = postVelocity.Magnitude > 0 and postVelocity or linear
			root.AssemblyAngularVelocity = angular
		end
		if humanoid.Parent then humanoid.CameraOffset = cameraOffset end
		if self.PendingRestore == pending then self.PendingRestore = nil end
	end, debug.traceback)

	if not ok then
		self.LastError = tostring(err)
		self:_restorePending()
		if self.Active then
			self:_notify("Invisible", "The invisibility loop failed and was safely stopped.", "Warning")
			self:Disable("loop error")
			self:_syncToggleOff()
		end
	end
	self.HideInProgress = false
end

function Controller:_disconnectCharacter()
	if self.DescendantConnection then self.DescendantConnection:Disconnect(); self.DescendantConnection = nil end
end

function Controller:_attachCharacter(character)
	self:_disconnectCharacter()
	self.Character = character
	self.Humanoid = character and character:FindFirstChildOfClass("Humanoid")
	self.Root = character and (character:FindFirstChild("HumanoidRootPart") or (self.Humanoid and self.Humanoid.RootPart))
	if self.Active and character then
		self.DescendantConnection = character.DescendantAdded:Connect(function(descendant)
			self:_trackVisual(descendant)
		end)
		for _, descendant in ipairs(character:GetDescendants()) do
			self:_trackVisual(descendant)
		end
	end
end

function Controller:Enable(characterOverride)
	if self.Destroyed then return false, "controller destroyed" end
	if self.Active then return true end
	if self.State ~= "OFF" then return false, "controller is " .. tostring(self.State) end

	local conflict = self:_movementConflict()
	if conflict then
		return false, "disable " .. conflict .. " before enabling Invisible"
	end

	local character = characterOverride or self.Player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and (character:FindFirstChild("HumanoidRootPart") or (humanoid and humanoid.RootPart))
	if not (character and humanoid and root and humanoid.Health > 0) then
		return false, "character, Humanoid, or HumanoidRootPart is unavailable"
	end
	if humanoid.Sit or humanoid.SeatPart then
		return false, "stand up before enabling Invisible"
	end

	self.State = "ENABLING"
	self.LastError = nil
	self.Transparency = setmetatable({}, { __mode = "k" })
	self.Active = true
	self:_attachCharacter(character)

	local ok, err = xpcall(function()
		-- Preserve the source's small entry adjustment, but never use a remote script.
		root.CFrame = root.CFrame * ENTRY_OFFSET
		for _, descendant in ipairs(character:GetDescendants()) do
			self:_trackVisual(descendant)
		end
		self.HeartbeatConnection = self.RunService.Heartbeat:Connect(function()
			if self.Active and self:_movementConflict() then
				self:_notify("Invisible", "A conflicting movement feature was enabled; Invisible has been disabled.", "Warning")
				self:Disable("movement conflict")
				self:_syncToggleOff()
				return
			end
			self:_hideStep()
		end)
		self.State = "ON"
	end, debug.traceback)

	if not ok then
		self.LastError = tostring(err)
		self.Active = false
		if self.HeartbeatConnection then self.HeartbeatConnection:Disconnect(); self.HeartbeatConnection = nil end
		self:_restorePending()
		self:_restoreVisuals()
		self:_disconnectCharacter()
		self.State = "OFF"
		return false, self.LastError
	end
	return true
end

function Controller:Disable(reason)
	if self.State == "OFF" or self.State == "DISABLING" then return true end
	self.State = "DISABLING"
	self.Active = false
	if self.HeartbeatConnection then self.HeartbeatConnection:Disconnect(); self.HeartbeatConnection = nil end
	self:_restorePending()

	-- Nothing is displaced on the way out: the pending restore above already put the root back
	-- exactly where the player was standing, so the character never sinks into the floor.
	self:_restoreVisuals()
	self:_disconnectCharacter()
	self.Character = nil
	self.Humanoid = nil
	self.Root = nil
	self.HideInProgress = false
	self.Paused = false
	self.State = "OFF"
	if reason and reason ~= "scope cleanup" and reason ~= "destroy" and reason ~= "respawn" then
		self.LastError = tostring(reason)
	end
	return true
end

function Controller:Toggle()
	if self.Active then return self:Disable() end
	return self:Enable()
end

function Controller:GetStatus()
	return {
		State = self.State,
		Active = self.Active,
		LastError = self.LastError,
		HasCharacter = self.Character ~= nil,
		HideInProgress = self.HideInProgress,
		Paused = self.Paused,
		Rearming = self.Rearming,
	}
end

function Controller:Destroy()
	if self.Destroyed then return end
	self.RearmToken = self.RearmToken + 1
	self.Rearming = false
	self:Disable("destroy")
	if self.CharacterConnection then self.CharacterConnection:Disconnect(); self.CharacterConnection = nil end
	self.Destroyed = true
end

-- Waits (bounded) for the respawned character to finish loading its Humanoid and root part.
local function waitForCharacter(character)
	local waiter = character and character.WaitForChild
	local function child(name)
		if type(waiter) == "function" then
			local ok, found = pcall(waiter, character, name, REARM_TIMEOUT)
			return ok and found or nil
		end
		return character and character:FindFirstChild(name)
	end
	local humanoid = character and (character:FindFirstChildOfClass("Humanoid") or child("Humanoid"))
	local root = character and (child("HumanoidRootPart") or (humanoid and humanoid.RootPart))
	return humanoid and root and true or false
end

-- Respawn invalidates every captured instance, so the old state is released first. The feature
-- toggle is still ON from the player's point of view, so the controller re-arms itself on the new
-- character as soon as it is usable instead of staying silently inert.
function Controller:_onRespawn(character)
	local wasActive = self.Active or self.Rearming
	self:Disable("respawn")
	if self.Destroyed or not wasActive then return end
	self.RearmToken = self.RearmToken + 1
	local token = self.RearmToken
	self.Rearming = true
	spawnTask(function()
		local ready = waitForCharacter(character)
		if self.Destroyed or token ~= self.RearmToken then return end
		self.Rearming = false
		if not ready then
			self.LastError = "respawned character did not finish loading"
			self:_notify("Invisible", "Respawned character was not ready; toggle Invisible again.", "Warning")
			self:_syncToggleOff()
			return
		end
		local ok, reason = self:Enable(character)
		if not ok then
			self.LastError = tostring(reason)
			self:_notify("Invisible", "Could not resume after respawn: " .. tostring(reason), "Warning")
			self:_syncToggleOff()
		end
	end)
end

function Controller:Start(scope)
	local ok, reason = self:Enable()
	if not ok then
		self:Destroy()
		return false, reason
	end
	self.CharacterConnection = self.Player.CharacterAdded:Connect(function(character)
		self:_onRespawn(character)
	end)
	if scope and type(scope.OnCleanup) == "function" then
		scope:OnCleanup(function() self:Destroy() end)
	end
	return true
end

return Controller
