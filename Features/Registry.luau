-- Features/Registry: module metadata + enable/disable via State. UI inspects this; it never touches feature code.
-- State contract: modules.<Name>.enabled (boolean). Setting it starts/stops the module.
local Registry = {}
Registry.__index = Registry

local DEFAULTS = {
	Description = "",
	Category = "General",
	Type = "Feature", -- "Feature" | "System"
	DefaultState = false,
	Hidden = false, -- hidden from UI lists (infrastructure modules)
}

local function enabledPath(name)
	return "modules." .. name .. ".enabled"
end

-- deps: { Lifecycle, State, Capabilities, Log }
function Registry.new(deps)
	local self = setmetatable({
		_lifecycle = deps.Lifecycle,
		_state = deps.State,
		_capabilities = deps.Capabilities,
		_log = deps.Log,
		_defs = {},
		_order = {},
		_unsubscribe = {},
		_listeners = {},
		_active = false,
	}, Registry)
	self._unsubscribeLifecycle = deps.Lifecycle:OnChange(function(name, status)
		-- A failed module cannot stay "enabled": keep the UI truthful.
		if status == "Failed" and self._state:Get(enabledPath(name)) == true then
			self._state:Set(enabledPath(name), false)
		end
		self:_notify("status", name)
	end)
	return self
end

function Registry:OnChange(listener)
	self._listeners[#self._listeners + 1] = listener
	return function()
		local i = table.find(self._listeners, listener)
		if i then
			table.remove(self._listeners, i)
		end
	end
end

function Registry:_notify(kind, name)
	for _, listener in ipairs({ table.unpack(self._listeners) }) do
		pcall(listener, kind, name)
	end
end

function Registry:Register(def)
	if type(def) ~= "table" or type(def.Name) ~= "string" or not def.Name:match("^[%w_]+$") then
		return false, "module Name must be a string of letters, digits or underscores"
	end
	if self._defs[def.Name] then
		return false, "module '" .. def.Name .. "' already registered"
	end
	for key, value in pairs(DEFAULTS) do
		if def[key] == nil then
			def[key] = value
		end
	end
	def.RequiredCapabilities = def.RequiredCapabilities or {}

	local name = def.Name
	self._defs[name] = def
	self._order[#self._order + 1] = name
	self._lifecycle:Add(def)

	local path = enabledPath(name)
	if self._state:Get(path) == nil then
		self._state:Set(path, def.DefaultState == true)
	end
	self._unsubscribe[#self._unsubscribe + 1] = self._state:Subscribe(path, function(enabled)
		self:_onEnabledChanged(name, enabled)
	end)

	local missing = self._capabilities:Missing(def.RequiredCapabilities)
	if #missing > 0 then
		self._log:Info("Registry", "'%s' unavailable (missing: %s)", name, table.concat(missing, ", "))
	end
	if self._active then
		self:_activateOne(name)
	end
	self:_notify("registered", name)
	return true
end

function Registry:_availability(name)
	local def = self._defs[name]
	local status, err = self._lifecycle:GetStatus(name)
	if status == "Failed" then
		return "Failed", err
	end
	local missing = self._capabilities:Missing(def.RequiredCapabilities)
	if #missing > 0 then
		return "Unavailable", "missing capabilities: " .. table.concat(missing, ", ")
	end
	return "Available", nil
end

function Registry:_onEnabledChanged(name, enabled)
	if not self._active or self:_availability(name) ~= "Available" then
		return
	end
	local def = self._defs[name]
	-- Value-only controls (for example intensity sliders) may declare themselves always active.
	if def and def.AlwaysActive then
		if self._lifecycle:GetStatus(name) ~= "Started" then
			self._lifecycle:Start(name)
		end
		return
	end
	if enabled then
		self._lifecycle:Start(name)
	else
		self._lifecycle:Stop(name)
	end
end

function Registry:_activateOne(name)
	if self:_availability(name) ~= "Available" then
		return
	end
	self._lifecycle:Init(name)
	local def = self._defs[name]
	if (def and def.AlwaysActive) or self._state:Get(enabledPath(name)) == true then
		self._lifecycle:Start(name)
	end
end

-- Deterministic activation: Init every available module, then Start the enabled ones, in registration order.
function Registry:Activate()
	if self._active then
		return
	end
	self._active = true
	for _, name in ipairs(self._order) do
		self:_activateOne(name)
	end
end

function Registry:Describe(name)
	local def = self._defs[name]
	if not def then
		return nil
	end
	local availability, reason = self:_availability(name)
	local status = self._lifecycle:GetStatus(name)
	return {
		Name = name,
		Description = def.Description,
		Category = def.Category,
		Type = def.Type,
		DefaultState = def.DefaultState,
		Hidden = def.Hidden,
		RequiredCapabilities = { table.unpack(def.RequiredCapabilities) },
		UI = def.UI,
		Availability = availability,
		Reason = reason,
		Status = status,
		Enabled = self._state:Get(enabledPath(name)) == true,
	}
end

-- filter: { Category, Type, Availability, IncludeHidden }
function Registry:List(filter)
	filter = filter or {}
	local result = {}
	for _, name in ipairs(self._order) do
		local info = self:Describe(name)
		if
			(filter.IncludeHidden or not info.Hidden)
			and (not filter.Category or info.Category == filter.Category)
			and (not filter.Type or info.Type == filter.Type)
			and (not filter.Availability or info.Availability == filter.Availability)
		then
			result[#result + 1] = info
		end
	end
	table.sort(result, function(a, b)
		if a.Category ~= b.Category then
			return a.Category < b.Category
		end
		return a.Name < b.Name
	end)
	return result
end

function Registry:SetEnabled(name, enabled)
	if not self._defs[name] then
		return false, "unknown module"
	end
	local availability, reason = self:_availability(name)
	if availability ~= "Available" then
		return false, reason
	end
	self._state:Set(enabledPath(name), enabled == true)
	return true
end

function Registry:Enable(name)
	return self:SetEnabled(name, true)
end

function Registry:Disable(name)
	return self:SetEnabled(name, false)
end

function Registry:Shutdown()
	self._active = false
	for _, disconnect in ipairs(self._unsubscribe) do
		disconnect()
	end
	self._unsubscribe = {}
	self._unsubscribeLifecycle()
	self._lifecycle:StopAll()
	self._lifecycle:DestroyAll()
	self._listeners = {}
end

return Registry
