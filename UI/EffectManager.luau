-- UI/EffectManager: the single place that animates background effects and gates micro-interactions.
--   * ONE Heartbeat connection for every registered effect, connected only while at least one effect is running
--     (nothing runs while all effects are off, paused, hidden-and-unregistered or destroyed).
--   * Effects step at their own low fixed rate and are skipped while their UI is not visible.
--   * A performance governor degrades, then stops, an effect that costs too much per step. A stopped effect reports why
--     (Status) and is retried the next time the user changes an effect setting.
--   * Settings are read through Core/EffectPolicy and followed live; effects never read settings themselves.
-- The manager is per runtime (keyed by the jk table). Every registration returns a handle that its owning Scope destroys,
-- so a renderer rebuild (theme change, style switch) leaves no connection or instance behind.
local ctx = ...
local Policy = ctx.Require("Core/EffectPolicy")
local Components = ctx.Require("UI/Components")
local VisualContract = ctx.Require("Core/VisualSystemContract")

local Manager = {}
Manager.__index = Manager

local managers = setmetatable({}, { __mode = "k" })

-- The engine's reduced-motion flag, or nil when it cannot be read (the property is not guaranteed on every client).
local function systemReduced()
	local ok, value = pcall(function()
		return UserSettings():GetService("UserGameSettings").ReducedMotion
	end)
	if ok and type(value) == "boolean" then
		return value
	end
	return nil
end
Manager.SystemReduced = systemReduced

function Manager.Get(jk)
	local manager = managers[jk]
	if not manager then
		manager = setmetatable({
			_jk = jk,
			_entries = {},
			_nextId = 0,
			_connection = nil,
			_subscriptions = nil,
			_listeners = {},
			_nextListener = 0,
			_pulses = setmetatable({}, { __mode = "k" }),
			_pulseScopes = setmetatable({}, { __mode = "k" }),
		}, Manager)
		managers[jk] = manager
	end
	return manager
end

function Manager:Policy()
	return Policy.Read(self._jk.State, systemReduced())
end

function Manager:ConstellationMode()
	return Policy.ConstellationMode(self:Policy())
end

-- selection: the table returned by ThemeStore.Resolve ({ Kind, Name }).
function Manager:DepthStrength(selection)
	local policy = self:Policy()
	return Policy.DepthStrength(policy, selection and selection.Kind, selection and selection.Name)
end

-- ------------------------------------------------------------ status (for Settings)
function Manager:Subscribe(listener)
	self._nextListener = self._nextListener + 1
	local id = self._nextListener
	self._listeners[id] = listener
	return function()
		self._listeners[id] = nil
	end
end

function Manager:_notify()
	for _, listener in pairs(self._listeners) do
		pcall(listener)
	end
end

-- Array of { Name, State = "running" | "static" | "idle" | "stopped", Reason? }
function Manager:Status()
	local out = {}
	for _, entry in pairs(self._entries) do
		local state = "idle"
		if entry.Failed then
			state = "stopped"
		elseif not entry.Paused then
			state = "running"
		elseif entry.Effect.StaticDrawn then
			state = "static"
		end
		out[#out + 1] = { Name = entry.Effect.Name or "Effect", State = state, Reason = entry.Failed }
	end
	table.sort(out, function(a, b) return a.Name < b.Name end)
	return out
end

function Manager:RunningCount()
	local count = 0
	for _, entry in pairs(self._entries) do
		if not entry.Paused then
			count = count + 1
		end
	end
	return count
end

-- ------------------------------------------------------------ loop ownership
function Manager:_sync()
	local running = self:RunningCount()
	if running > 0 and not self._connection then
		self._connection = game:GetService("RunService").Heartbeat:Connect(function(dt)
			self:_tick(dt)
		end)
	elseif running == 0 and self._connection then
		self._connection:Disconnect()
		self._connection = nil
	end
end

function Manager:_watch()
	if self._subscriptions then
		return
	end
	local state = self._jk.State
	local function changed()
		self:Refresh()
	end
	self._subscriptions = { state:Subscribe("settings.ui.effects", changed), state:Subscribe(Policy.Paths.reduceMotion, changed) }
end

function Manager:_unwatch()
	if self._subscriptions then
		for _, disconnect in ipairs(self._subscriptions) do
			disconnect()
		end
		self._subscriptions = nil
	end
end

function Manager:_fail(entry, reason)
	entry.Failed = reason
	entry.Paused = true
	local log = self._jk.Log
	if log and log.Warn then
		log:Warn("Effects", "%s stopped: %s", tostring(entry.Effect.Name), tostring(reason))
	end
	self:_sync()
	self:_notify()
end

function Manager:_tick(dt)
	-- Discard pathological frame stalls instead of feeding huge simulation deltas to every effect.
	dt = VisualContract.ClampDelta(dt, 0.25)
	for _, entry in pairs(self._entries) do
		if not entry.Paused then
			entry.Accumulated = entry.Accumulated + dt
			local interval = 1 / math.max(1, entry.Effect.Rate or 15)
			if entry.Accumulated >= interval then
				local elapsed = entry.Accumulated
				entry.Accumulated = 0
				local visible = true
				if entry.Effect.IsVisible then
					local okVisible, result = pcall(entry.Effect.IsVisible)
					visible = okVisible and result == true
				end
				if visible then
					local started = os.clock()
					local ok, err = pcall(entry.Effect.Step, elapsed)
					local cost = (os.clock() - started) * 1000
					if not ok then
						self:_fail(entry, "error: " .. tostring(err))
					else
						local action = entry.Governor:Record(cost)
						if action == "degrade" then
							if entry.Effect.Degrade then
								pcall(entry.Effect.Degrade)
							end
							entry.Effect.Rate = math.max(6, (entry.Effect.Rate or 15) * 0.6)
							self:_notify()
						elseif action == "stop" then
							self:_fail(entry, "paused to protect performance")
						end
					end
				end
			end
		end
	end
end

-- Re-evaluate every effect against the current settings (called on any effect/reduced-motion setting change).
-- A stopped effect gets a fresh chance.
function Manager:Refresh()
	local policy = self:Policy()
	for _, entry in pairs(self._entries) do
		local degraded = entry.Governor.Level > 0 or (entry.BaseRate and entry.Effect.Rate ~= entry.BaseRate)
		if degraded then
			if entry.Effect.ResetQuality then
				local ok, err = pcall(entry.Effect.ResetQuality)
				if not ok and self._jk.Log and self._jk.Log.Warn then
					self._jk.Log:Warn("Effects", "%s quality reset failed: %s", tostring(entry.Effect.Name), tostring(err))
				end
			else
				entry.Effect.Rate = entry.BaseRate or entry.Effect.Rate
			end
		end
		entry.Failed = nil
		entry.Governor:Reset()
		if entry.Effect.Refresh then
			local ok, err = pcall(entry.Effect.Refresh, policy)
			if not ok and self._jk.Log then
				self._jk.Log:Warn("Effects", "%s refresh failed: %s", tostring(entry.Effect.Name), tostring(err))
			end
		end
	end
	self:_sync()
	self:_notify()
end

-- effect = { Name, Rate (Hz), Step(dt), IsVisible?(), Refresh?(policy), Degrade?(), StaticDrawn?, Paused? }
-- Returns { SetPaused(flag), Destroy() }. The scope (if given) destroys the handle.
function Manager:Register(effect, scope)
	local valid, reason = VisualContract.ValidateEffect(effect)
	if not valid then
		if self._jk.Log and self._jk.Log.Warn then self._jk.Log:Warn("Effects", "registration rejected: %s", tostring(reason)) end
		error("invalid visual effect: " .. tostring(reason), 2)
	end
	self._nextId = self._nextId + 1
	local id = self._nextId
	local entry = {
		Effect = effect,
		BaseRate = effect.Rate or 15,
		Accumulated = 0,
		Paused = effect.Paused == true,
		Governor = Policy.NewGovernor(),
	}
	self._entries[id] = entry
	self:_watch()
	self:_sync()
	local handle = {}
	function handle.SetPaused(flag)
		if self._entries[id] and entry.Paused ~= (flag == true) then
			entry.Paused = flag == true
			entry.Accumulated = 0
			self:_sync()
			self:_notify()
		end
	end
	function handle.Destroy()
		if self._entries[id] then
			self._entries[id] = nil
			if next(self._entries) == nil then
				self:_unwatch()
			end
			self:_sync()
			self:_notify()
		end
	end
	if scope and scope.OnCleanup then
		scope:OnCleanup(handle.Destroy)
	end
	return handle
end

-- ------------------------------------------------------------ micro-interactions
local function clearPulses(self)
	for _, cleanup in pairs(self._pulses) do
		cleanup()
	end
end

-- Brief accent outline on a control (e.g. the tab that was just selected). At most one pulse per target; gated by the
-- effects master switch, the pulse toggle and reduced motion. Returns whether a pulse was started.
function Manager:Pulse(target, color, scope)
	if not Policy.PulseAllowed(self:Policy()) then
		return false
	end
	if typeof(target) ~= "Instance" or not target.Parent then
		return false
	end
	local previous = self._pulses[target]
	if previous then
		previous()
	end
	local stroke = Instance.new("UIStroke")
	stroke.Name = "SelectionPulse"
	stroke.Color = color
	stroke.Thickness = 1.5
	stroke.Transparency = 0.25
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = target
	local tween
	local finished = false
	local function cleanup()
		if finished then
			return
		end
		finished = true
		self._pulses[target] = nil
		if tween then
			pcall(function() tween:Cancel() end)
		end
		pcall(function() stroke:Destroy() end)
	end
	self._pulses[target] = cleanup
	tween = Components.Tween(stroke, 0.45, { Transparency = 1 })
	task.delay(0.5, cleanup)
	-- One cleanup registration per scope (not per pulse), so repeated tab changes never grow the scope's cleanup list.
	if scope and scope.OnCleanup and not self._pulseScopes[scope] then
		self._pulseScopes[scope] = true
		scope:OnCleanup(function()
			self._pulseScopes[scope] = nil
			clearPulses(self)
		end)
	end
	return true
end

return Manager
