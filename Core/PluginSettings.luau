-- Core/PluginSettings: namespaced, schema-validated, versioned settings for plugins, stored in the existing `settings` branch
-- (saved by the existing persistence; nothing separate).
--
--   settings.pluginconfig.<namespace>.v          saved schema version (whole number)
--   settings.pluginconfig.<namespace>.d.<key>    one validated primitive per declared key
--   settings.pluginconfig.<namespace>.preset     the user's choice to use the plugin's visual preset (see PluginUI)
--
-- Guarantees:
--   * ISOLATION   a plugin only ever receives a handle bound to its own namespace and declared keys. Keys are plain identifiers, so
--                 there is no way to address another namespace or a core setting through a key.
--   * VALIDATION  every Set is checked against the declared schema; every read re-validates saved data and falls back to the default
--                 (reported in Problems) instead of passing hand-edited values to plugin code.
--   * VERSIONING  saved data carries a schema version; an upgrade runs the plugin's explicit Migrate(oldVersion, oldData); a failed
--                 migration keeps the old data untouched and retries next time; data saved by a NEWER version is never overwritten.
--   * RETENTION   disabling or unloading a plugin never deletes its data. Only PluginSettings:Clear (an explicit user action) does.
--   * RESET       the core Reset buttons do not include this branch (tested).
-- Pure Lua/Luau common subset; tested under plain Lua 5.3 in the offline development suite
local PluginSettings = {}
PluginSettings.__index = PluginSettings

local BASE = "settings.pluginconfig"
PluginSettings.Base = BASE
PluginSettings.MAX_KEYS = 64
PluginSettings.MAX_NAMESPACES = 50
PluginSettings.MAX_STRING = 200 -- matches the persistence string cap, so a saved value is never silently dropped on reload

local TYPES = { boolean = true, number = true, string = true, enum = true }

-- "My-Plugin" -> "my_plugin" (plugin names allow hyphens; persistence keys do not)
function PluginSettings.Namespace(pluginName)
	if type(pluginName) ~= "string" or pluginName == "" or #pluginName > 24 or not pluginName:match("^[%w_%-]+$") then return nil end
	return (pluginName:lower():gsub("%-", "_"))
end

local function validValue(rule, value)
	if rule.Type == "boolean" then
		return type(value) == "boolean"
	elseif rule.Type == "number" then
		if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return false end
		if rule.Integer and value ~= math.floor(value) then return false end
		if rule.Min and value < rule.Min then return false end
		if rule.Max and value > rule.Max then return false end
		return true
	elseif rule.Type == "string" then
		return type(value) == "string" and #value <= (rule.MaxLength or PluginSettings.MAX_STRING) and not value:find("%c")
	elseif rule.Type == "enum" then
		for _, allowed in ipairs(rule.Values) do if allowed == value then return true end end
		return false
	end
	return false
end

local function copyList(list) local out = {} for i, v in ipairs(list) do out[i] = v end return out end

-- Returns a normalised schema or (nil, reason).
function PluginSettings.ValidateSchema(schema)
	if type(schema) ~= "table" then return nil, "schema must be a table" end
	local out, count = {}, 0
	for key, rule in pairs(schema) do
		count = count + 1
		if count > PluginSettings.MAX_KEYS then return nil, "a plugin may declare at most " .. PluginSettings.MAX_KEYS .. " settings" end
		if type(key) ~= "string" or not key:match("^[A-Za-z][A-Za-z0-9_]*$") or #key > 32 then return nil, "setting key '" .. tostring(key) .. "' must be a plain identifier (letters, digits, underscores; at most 32)" end
		if type(rule) ~= "table" or not TYPES[rule.Type] then return nil, "setting '" .. key .. "' needs a Type of boolean, number, string or enum" end
		local normal = { Type = rule.Type, Default = rule.Default, Min = rule.Min, Max = rule.Max, Integer = rule.Integer == true, MaxLength = rule.MaxLength }
		if rule.Type == "enum" then
			if type(rule.Values) ~= "table" or #rule.Values == 0 or #rule.Values > 32 then return nil, "enum setting '" .. key .. "' needs a list of 1-32 Values" end
			for _, v in ipairs(rule.Values) do if type(v) ~= "string" or #v > 40 or v:find("%c") then return nil, "enum setting '" .. key .. "' values must be short strings" end end
			normal.Values = copyList(rule.Values)
		end
		if rule.Type == "number" and ((rule.Min ~= nil and type(rule.Min) ~= "number") or (rule.Max ~= nil and type(rule.Max) ~= "number") or (rule.Min and rule.Max and rule.Min > rule.Max)) then return nil, "number setting '" .. key .. "' has an invalid Min/Max" end
		if rule.Type == "string" and rule.MaxLength ~= nil and (type(rule.MaxLength) ~= "number" or rule.MaxLength < 0 or rule.MaxLength > PluginSettings.MAX_STRING) then return nil, "string setting '" .. key .. "' MaxLength must be 0-" .. PluginSettings.MAX_STRING end
		if rule.Default == nil or not validValue(normal, rule.Default) then return nil, "setting '" .. key .. "' needs a Default that satisfies its own rules" end
		out[key] = normal
	end
	return out
end

function PluginSettings.new(state, log)
	return setmetatable({ _state = state, _log = log, _owners = {} }, PluginSettings)
end

local function path(ns, ...) return BASE .. "." .. ns .. (select("#", ...) > 0 and ("." .. table.concat({ ... }, ".")) or "") end

-- spec: { Version = whole number >= 1 (default 1), Schema = {...}, Migrate = function(oldVersion, oldData) -> newData }
-- Returns a handle bound to this plugin, or (nil, reason). Calling it again for the same plugin replaces the handle (same data).
function PluginSettings:Define(pluginName, spec)
	local ns = PluginSettings.Namespace(pluginName)
	if not ns then return nil, "invalid plugin name" end
	if type(spec) ~= "table" then return nil, "settings spec must be a table" end
	if self._owners[ns] and self._owners[ns] ~= pluginName then return nil, "the settings namespace '" .. ns .. "' belongs to another plugin" end
	local version = spec.Version == nil and 1 or spec.Version
	if type(version) ~= "number" or version ~= math.floor(version) or version < 1 or version > 1e6 then return nil, "Version must be a whole number of at least 1" end
	if spec.Migrate ~= nil and type(spec.Migrate) ~= "function" then return nil, "Migrate must be a function" end
	local schema, reason = PluginSettings.ValidateSchema(spec.Schema or {})
	if not schema then return nil, reason end
	local saved = self._state:Get(BASE)
	local namespaces = 0
	if type(saved) == "table" then for _ in pairs(saved) do namespaces = namespaces + 1 end end
	if namespaces >= PluginSettings.MAX_NAMESPACES and (type(saved) ~= "table" or saved[ns] == nil) then return nil, "too many plugins have saved settings" end
	self._owners[ns] = pluginName

	local state, problems = self._state, {}
	local function note(message) problems[#problems + 1] = message end

	-- version handling
	local savedVersion = state:Get(path(ns, "v"))
	local data = state:Get(path(ns, "d"))
	if savedVersion ~= nil and (type(savedVersion) ~= "number" or savedVersion ~= math.floor(savedVersion) or savedVersion < 1) then
		note("saved version was invalid; treated as 1")
		savedVersion = 1
	end
	if savedVersion == nil then savedVersion = (type(data) == "table" and next(data) ~= nil) and 1 or version end
	local readOnly = false
	if savedVersion > version then
		note("settings were saved by a newer version of this plugin; they are used read-only and will not be overwritten")
		readOnly = true
	elseif savedVersion < version then
		if spec.Migrate and type(data) == "table" then
			local copy = {}
			for k, v in pairs(data) do copy[k] = v end
			local ok, migrated = pcall(spec.Migrate, savedVersion, copy)
			if ok and type(migrated) == "table" then
				state:Set(path(ns, "d"), nil)
				for key, value in pairs(migrated) do
					if schema[key] and validValue(schema[key], value) then state:Set(path(ns, "d", key), value) else note("migration produced an invalid value for '" .. tostring(key) .. "'; default used") end
				end
				state:Set(path(ns, "v"), version)
				savedVersion = version
			else
				note("migration from version " .. savedVersion .. " failed" .. (ok and "" or (": " .. tostring(migrated))) .. "; your saved values are kept untouched and will be retried")
				readOnly = true
			end
		else
			state:Set(path(ns, "v"), version) -- nothing to migrate (no data or no migrator): adopt the new version
			savedVersion = version
		end
	elseif state:Get(path(ns, "v")) == nil then
		state:Set(path(ns, "v"), version)
	end

	local handle = { Namespace = ns, Version = version }
	local function stored(key)
		local d = state:Get(path(ns, "d"))
		if type(d) ~= "table" then return nil end
		return d[key]
	end
	function handle.Get(key)
		local rule = type(key) == "string" and schema[key] or nil
		if not rule then return nil, "unknown setting '" .. tostring(key) .. "'" end
		local value = stored(key)
		if value == nil then return rule.Default end
		if validValue(rule, value) then return value end
		note("saved value for '" .. key .. "' was invalid; default used")
		return rule.Default
	end
	function handle.Set(key, value)
		local rule = type(key) == "string" and schema[key] or nil
		if not rule then return false, "unknown setting '" .. tostring(key) .. "'" end
		if readOnly then return false, "settings were saved by a newer version and are read-only" end
		if not validValue(rule, value) then return false, "invalid value for '" .. key .. "' (expected " .. rule.Type .. (rule.Min and (" >= " .. rule.Min) or "") .. (rule.Max and (" <= " .. rule.Max) or "") .. ")" end
		state:Set(path(ns, "d", key), value)
		return true
	end
	function handle.Reset(key)
		if not schema[key] then return false, "unknown setting '" .. tostring(key) .. "'" end
		if readOnly then return false, "read-only" end
		state:Set(path(ns, "d", key), nil)
		return true
	end
	function handle.ResetAll()
		if readOnly then return false, "read-only" end
		state:Set(path(ns, "d"), nil)
		return true
	end
	function handle.All()
		local out = {}
		for key in pairs(schema) do out[key] = handle.Get(key) end
		return out
	end
	function handle.Problems() local copy = {} for i, p in ipairs(problems) do copy[i] = p end return copy end
	function handle.ReadOnly() return readOnly end
	function handle.Schema() return schema end
	function handle.GetPreset() return state:Get(path(ns, "preset")) == true end
	function handle.SetPreset(value)
		if type(value) ~= "boolean" then return false, "expected true or false" end
		state:Set(path(ns, "preset"), value)
		return true
	end
	return handle
end

-- Explicit, user-initiated removal of everything saved for one plugin. Nothing else calls this.
function PluginSettings:Clear(pluginName)
	local ns = PluginSettings.Namespace(pluginName)
	if not ns then return false end
	self._state:Set(path(ns), nil)
	return true
end

-- Namespaces that have saved data (including plugins that are not currently installed), for the management UI.
function PluginSettings:Saved()
	local out, saved = {}, self._state:Get(BASE)
	if type(saved) == "table" then
		for ns, record in pairs(saved) do
			if type(ns) == "string" and ns:match("^[a-z0-9_]+$") and type(record) == "table" then
				local keys = 0
				if type(record.d) == "table" then for _ in pairs(record.d) do keys = keys + 1 end end
				out[#out + 1] = { Namespace = ns, Version = record.v, Keys = keys }
			end
		end
	end
	table.sort(out, function(a, b) return a.Namespace < b.Namespace end)
	return out
end

return PluginSettings
