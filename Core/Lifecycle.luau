-- Core/Lifecycle: deterministic Init/Start/Stop/Destroy with resource ownership (Scope).
-- Statuses: Registered -> Initialized -> Started <-> Stopped -> Destroyed ; any failure -> Failed.
local Scope = {}
Scope.__index = Scope

function Scope.new(name, log)
	return setmetatable({ Name = name, _log = log, _items = {}, _dead = false }, Scope)
end

function Scope:OnCleanup(fn)
	if self._dead then
		pcall(fn)
		return fn
	end
	self._items[#self._items + 1] = fn
	return fn
end

function Scope:Connect(signal, fn)
	local connection = signal:Connect(fn)
	self:OnCleanup(function()
		connection:Disconnect()
	end)
	return connection
end

function Scope:Spawn(fn, ...)
	local log, name = self._log, self.Name
	local thread = task.spawn(function(...)
		local ok, err = pcall(fn, ...)
		if not ok and log then
			log:Error(name, "task failed: %s", tostring(err))
		end
	end, ...)
	self:OnCleanup(function()
		pcall(task.cancel, thread)
	end)
	return thread
end

function Scope:Delay(seconds, fn)
	local thread = task.delay(seconds, fn)
	self:OnCleanup(function()
		pcall(task.cancel, thread)
	end)
	return thread
end

function Scope:Instance(instance)
	self:OnCleanup(function()
		instance:Destroy()
	end)
	return instance
end

function Scope:Subscribe(state, path, callback, options)
	local disconnect = state:Subscribe(path, callback, options)
	self:OnCleanup(disconnect)
	return disconnect
end

-- Runs all cleanups (reverse order). Scope stays usable (run scopes are reused across Stop/Start).
function Scope:Cleanup()
	local items = self._items
	self._items = {}
	for i = #items, 1, -1 do
		local ok, err = pcall(items[i])
		if not ok and self._log then
			self._log:Warn(self.Name, "cleanup error: %s", tostring(err))
		end
	end
end

function Scope:Destroy()
	self._dead = true
	self:Cleanup()
end

local Lifecycle = {}
Lifecycle.__index = Lifecycle
Lifecycle.Scope = Scope

local function handler(err)
	return tostring(err) .. "\n" .. debug.traceback("", 2)
end

function Lifecycle.new(log, getRuntime)
	return setmetatable({
		_log = log,
		_getRuntime = getRuntime,
		_records = {},
		_order = {},
		_listeners = {},
	}, Lifecycle)
end

function Lifecycle:Add(def)
	local name = def.Name
	if self._records[name] then
		return false, "module '" .. tostring(name) .. "' already added"
	end
	self._records[name] = {
		Def = def,
		Status = "Registered",
		Error = nil,
		Initialized = false,
		Lifetime = Scope.new(name .. "/Lifetime", self._log),
		Run = Scope.new(name .. "/Run", self._log),
	}
	self._order[#self._order + 1] = name
	return true
end

function Lifecycle:OnChange(listener)
	self._listeners[#self._listeners + 1] = listener
	return function()
		local i = table.find(self._listeners, listener)
		if i then
			table.remove(self._listeners, i)
		end
	end
end

function Lifecycle:GetStatus(name)
	local rec = self._records[name]
	if rec then
		return rec.Status, rec.Error
	end
	return nil
end

function Lifecycle:_set(name, rec, status, err)
	rec.Status = status
	rec.Error = err
	for _, listener in ipairs({ table.unpack(self._listeners) }) do
		pcall(listener, name, status, err)
	end
end

function Lifecycle:_call(name, rec, hook)
	local fn = rec.Def[hook]
	if type(fn) ~= "function" then
		return true
	end
	local env = {
		Name = name,
		Jkrouzt = self._getRuntime(),
		Log = self._log:Tag(name),
		Scope = rec.Run, -- cleaned on Stop/Destroy
		Lifetime = rec.Lifetime, -- cleaned on Destroy
	}
	local ok, err = xpcall(fn, handler, env)
	return ok, err
end

function Lifecycle:_fail(name, rec, hook, err)
	self._log:Error(name, "%s failed: %s", hook, tostring(err))
	rec.Run:Cleanup()
	rec.Lifetime:Cleanup()
	self:_set(name, rec, "Failed", tostring(err))
	return false, tostring(err)
end

function Lifecycle:Init(name)
	local rec = self._records[name]
	if not rec then
		return false, "unknown module"
	end
	if rec.Status == "Initialized" or rec.Status == "Started" or rec.Status == "Stopped" then
		return true
	end
	if rec.Status ~= "Registered" then
		return false, "cannot init from status " .. rec.Status
	end
	local ok, err = self:_call(name, rec, "Init")
	if not ok then
		return self:_fail(name, rec, "Init", err)
	end
	rec.Initialized = true
	self:_set(name, rec, "Initialized")
	return true
end

function Lifecycle:Start(name)
	local rec = self._records[name]
	if not rec then
		return false, "unknown module"
	end
	if rec.Status == "Started" then
		return true
	end
	if rec.Status == "Registered" then
		local ok, err = self:Init(name)
		if not ok then
			return false, err
		end
	end
	if rec.Status ~= "Initialized" and rec.Status ~= "Stopped" then
		return false, "cannot start from status " .. rec.Status
	end
	local ok, err = self:_call(name, rec, "Start")
	if not ok then
		return self:_fail(name, rec, "Start", err)
	end
	self:_set(name, rec, "Started")
	return true
end

function Lifecycle:Stop(name)
	local rec = self._records[name]
	if not rec then
		return false, "unknown module"
	end
	if rec.Status ~= "Started" then
		return true
	end
	local ok, err = self:_call(name, rec, "Stop")
	if not ok then
		self._log:Warn(name, "Stop hook failed: %s", tostring(err))
	end
	rec.Run:Cleanup() -- always release run-scoped resources, even if Stop errored
	self:_set(name, rec, "Stopped")
	return true
end

function Lifecycle:Destroy(name)
	local rec = self._records[name]
	if not rec then
		return false, "unknown module"
	end
	if rec.Status == "Destroyed" then
		return true
	end
	self:Stop(name)
	if rec.Initialized then
		local ok, err = self:_call(name, rec, "Destroy")
		if not ok then
			self._log:Warn(name, "Destroy hook failed: %s", tostring(err))
		end
	end
	rec.Run:Destroy()
	rec.Lifetime:Destroy()
	self:_set(name, rec, "Destroyed")
	return true
end

-- Failed -> Registered so it may be initialized again.
function Lifecycle:Reset(name)
	local rec = self._records[name]
	if rec and rec.Status == "Failed" then
		rec.Initialized = false
		self:_set(name, rec, "Registered")
		return true
	end
	return false
end

function Lifecycle:StopAll()
	for i = #self._order, 1, -1 do
		self:Stop(self._order[i])
	end
end

function Lifecycle:DestroyAll()
	for i = #self._order, 1, -1 do
		self:Destroy(self._order[i])
	end
end

return Lifecycle
