-- Core/PluginManager: Jkrouzt-native local extension loader.
-- Plugin contract: return { ApiVersion = 2, Name, Version, Description, Init(api) }.
-- Plugins can extend the shared Admin command engine and contribute owned UI sections.
local PluginManager = {}
PluginManager.__index = PluginManager

local API_VERSION = 2
local NAME_PATTERN = "^[%w_%-]+$"
local MAX_PLUGIN_NAME = 24 -- matches PluginSettings.Namespace
local MAX_SOURCE_BYTES = 512 * 1024

function PluginManager.new(jk, commandRegistry, log)
	local self = setmetatable({
		Jkrouzt = jk, Registry = commandRegistry, Log = log,
		Loaded = {}, _loading = {}, _destroyed = false,
		Folder = tostring((jk.Config.Plugins and jk.Config.Plugins.Folder) or "Jkrouzt/Plugins"),
	}, PluginManager)
	return self
end

function PluginManager:_path(name)
	if type(name) ~= "string" or #name > MAX_PLUGIN_NAME or not name:match(NAME_PATTERN) then
		return nil, "plugin name may contain only letters, digits, underscores, and hyphens"
	end
	return self.Folder .. "/" .. name .. ".luau"
end

function PluginManager:_read(name)
	local path, reason = self:_path(name)
	if not path then return nil, reason end
	local fs = self.Jkrouzt.Capabilities:Get("Filesystem")
	if not fs or not fs:IsAvailable() then return nil, "executor filesystem capability is unavailable" end
	local okExists, exists = fs:Invoke("Exists", path)
	if not okExists or not exists then return nil, "plugin file not found: " .. path end
	local okRead, source = fs:Invoke("Read", path)
	if not okRead or type(source) ~= "string" then return nil, "could not read plugin file: " .. tostring(source) end
	if #source == 0 then return nil, "plugin file is empty" end
	if #source > MAX_SOURCE_BYTES then return nil, "plugin exceeds the 512 KiB source limit" end
	return source, path
end

function PluginManager:_api(record)
	local manager, jk, registry = self, self.Jkrouzt, self.Registry
	local api = {
		ApiVersion = API_VERSION,
		Jkrouzt = jk,
		Plugin = { Name = record.Name, Version = record.Version, Description = record.Description },
	}
	function api.OnCleanup(callback)
		if type(callback) ~= "function" then error("OnCleanup expects a function", 2) end
		if record.Unloading then pcall(callback); return callback end
		record.Cleanups[#record.Cleanups + 1] = callback
		return callback
	end
	function api.RegisterCommand(definition)
		if record.Unloading then return false, "plugin is unloading" end
		if type(definition) ~= "table" then return false, "command definition must be a table" end
		local command = {}
		for key, value in pairs(definition) do command[key] = value end
		command.Category = "Plugin: " .. record.Name
		local ok, result = registry:Register(command)
		if ok then
			record.Commands[#record.Commands + 1] = result.Name
			return true, result
		end
		return false, result
	end
	function api.Notify(title, message, level)
		if jk.UI and type(jk.UI.Notify) == "function" then
			return jk.UI:Notify(tostring(title or record.Name), tostring(message or ""), level or "Info", 4)
		end
		return false, "UI notifications unavailable"
	end
	function api.Log(message, ...)
		jk.Log:Info("Plugin/" .. record.Name, tostring(message), ...)
	end
	-- Plugins that load more source must do it through the gateway (it reviews the text and may ask the user).
	function api.RunSource(source, chunkName)
		if not jk.Security then return { Outcome = "blocked", Approved = false, Ran = false, Error = "security gateway unavailable" } end
		return jk.Security:Execute({ Kind = "source", Source = source, Name = "plugin:" .. record.Name, ChunkName = chunkName })
	end
	function api.GetPlugin(name)
		return manager:Get(name)
	end
	-- The UI surface is per plugin and owns every section, callback and runtime value it creates.
	api.UI = jk.PluginUI and jk.PluginUI:ForPlugin(record.Name) or nil
	return api
end

function PluginManager:Load(name, options)
	options = options or {}
	local jk = self.Jkrouzt
	if self._destroyed then return false, "plugin manager has been destroyed" end
	if type(name) ~= "string" or #name > MAX_PLUGIN_NAME or not name:match(NAME_PATTERN) then
		return false, "invalid plugin name"
	end
	local key = name:lower()
	if self.Loaded[key] then return false, "plugin is already loaded" end
	if self._loading[key] then return false, "plugin is already being loaded" end
	self._loading[key] = true
	local source, pathOrError = self:_read(name)
	if not source then self._loading[key] = nil; return false, pathOrError end
	-- Plugin source is reviewed and compiled ONLY by the security gateway (fail closed if it is missing). Silent loads (startup
	-- autoload) cannot ask the user, so a plugin that needs a decision is skipped and reported instead of run.
	local security = self.Jkrouzt.Security
	if not security then self._loading[key] = nil; return false, "the security gateway is unavailable, so the plugin was not loaded" end
	local review = security:Review({ Kind = "plugin", Name = name, Source = source, Interactive = not options.Silent, ChunkName = "=JkrouztPlugin/" .. name })
	if not review.Approved then
		self._loading[key] = nil
		return false, "plugin not loaded by Jkrouzt Security (" .. tostring(review.Outcome) .. "): " .. tostring(review.Message)
	end
	local chunk, compileError = security:Compile(review, "=JkrouztPlugin/" .. name)
	if type(chunk) ~= "function" then
		self._loading[key] = nil
		return false, "plugin compile failed: " .. tostring(compileError)
	end
	local okRun, manifest = xpcall(chunk, function(err) return tostring(err) .. "\n" .. debug.traceback("", 2) end)
	if not okRun then self._loading[key] = nil; return false, "plugin evaluation failed: " .. tostring(manifest) end
	if type(manifest) ~= "table" then self._loading[key] = nil; return false, "plugin must return a manifest table" end
	if manifest.ApiVersion ~= API_VERSION then
		self._loading[key] = nil
		return false, "plugin API mismatch (expected " .. API_VERSION .. ", got " .. tostring(manifest.ApiVersion) .. ")"
	end
	if type(manifest.Name) ~= "string" or manifest.Name:lower() ~= key then
		self._loading[key] = nil
		return false, "manifest Name must match the plugin filename ('" .. name .. "')"
	end
	if type(manifest.Init) ~= "function" then self._loading[key] = nil; return false, "manifest Init(api) function is required" end
	local record = {
		Name = name, Version = tostring(manifest.Version or "0.0.0"), SourceHash = review.Hash,
		Description = tostring(manifest.Description or ""), Path = pathOrError,
		Commands = {}, Cleanups = {}, Status = "Loading", Unloading = false,
	}
	local api = self:_api(record)
	record.UI = api.UI
	local okInit, initResult = xpcall(function() return manifest.Init(api) end, function(err)
		return tostring(err) .. "\n" .. debug.traceback("", 2)
	end)
	if not okInit then
		record.Unloading = true
		if record.UI and record.UI.Teardown then pcall(record.UI.Teardown) end
		for i = #record.Commands, 1, -1 do pcall(function() self.Registry:Unregister(record.Commands[i]) end) end
		for i = #record.Cleanups, 1, -1 do pcall(record.Cleanups[i]) end
		self._loading[key] = nil
		return false, "plugin initialization failed: " .. tostring(initResult)
	end
	if type(initResult) == "function" then record.Cleanups[#record.Cleanups + 1] = initResult end
	-- Init must finish before contributed sections become navigable. A failure rolls the whole
	-- plugin back, including any sections registered before the failing section's hook.
	if api.UI then
		local enabled, enableErr = true, nil
		for _, id in ipairs(api.UI._sectionIds()) do
			local ok, reason = jk.Sections:Enable(id)
			if not ok then enabled, enableErr = false, reason; break end
		end
		if not enabled then
			if jk.Awareness then pcall(function() jk.Awareness:Post("plugins", "section_init:" .. name, name .. " page could not start", "The plugin page failed during initialization: " .. tostring(enableErr) .. ". The plugin load was rolled back.", "Warning") end) end
			pcall(function() api.UI.Teardown() end)
			for i = #record.Commands, 1, -1 do pcall(function() self.Registry:Unregister(record.Commands[i]) end) end
			for i = #record.Cleanups, 1, -1 do pcall(record.Cleanups[i]) end
			self._loading[key] = nil
			return false, "plugin section initialization failed: " .. tostring(enableErr)
		end
	end
	record.Status = "Loaded"
	self.Loaded[key] = record
	self._loading[key] = nil
	self.Log:Info("PluginManager", "loaded %s v%s (%d commands)", record.Name, record.Version, #record.Commands)
	if not options.Silent then api.Notify("Plugin Loaded", record.Name .. " v" .. record.Version, "Success") end
	return true, self:Describe(name)
end

function PluginManager:Unload(name)
	local key = type(name) == "string" and name:lower() or ""
	local record = self.Loaded[key]
	if not record then return false, "plugin is not loaded" end
	record.Unloading = true
	if record.UI and record.UI.Teardown then pcall(record.UI.Teardown) end
	for i = #record.Commands, 1, -1 do
		local ok, reason = self.Registry:Unregister(record.Commands[i])
		if not ok then self.Log:Warn("PluginManager", "could not unregister %s: %s", record.Commands[i], tostring(reason)) end
	end
	for i = #record.Cleanups, 1, -1 do
		local ok, err = pcall(record.Cleanups[i])
		if not ok then self.Log:Warn("Plugin/" .. record.Name, "cleanup failed: %s", tostring(err)) end
	end
	self.Loaded[key] = nil
	self.Log:Info("PluginManager", "unloaded %s", record.Name)
	return true, record.Name .. " unloaded"
end

function PluginManager:Install(name)
	local ok, result = self:Load(name)
	if not ok then return false, result end
	self.Jkrouzt.State:Set("settings.plugins." .. name, true)
	return true, result
end

function PluginManager:Remove(name)
	if type(name) ~= "string" or #name > MAX_PLUGIN_NAME or not name:match(NAME_PATTERN) then return false, "invalid plugin name" end
	local key = name:lower()
	if self.Loaded[key] then self:Unload(name) end
	self.Jkrouzt.State:Set("settings.plugins." .. key, false)
	return true, name .. " removed from the enabled plugin list"
end

function PluginManager:LoadInstalled()
	local installed = self.Jkrouzt.State:Get("settings.plugins")
	if type(installed) ~= "table" then return end
	for name, enabled in pairs(installed) do
		if enabled == true and type(name) == "string" and #name <= MAX_PLUGIN_NAME and name:match(NAME_PATTERN) then
			local ok, reason = self:Load(name, { Silent = true })
			if not ok then self.Log:Warn("PluginManager", "startup load failed for %s: %s", name, tostring(reason)) end
		end
	end
end

function PluginManager:Describe(name)
	local record = self.Loaded[type(name) == "string" and name:lower() or ""]
	if not record then return nil end
	return { Name = record.Name, Version = record.Version, Description = record.Description, Path = record.Path, Status = record.Status, CommandCount = #record.Commands, SourceHash = record.SourceHash }
end

function PluginManager:List()
	local list = {}
	for _, record in pairs(self.Loaded) do list[#list + 1] = self:Describe(record.Name) end
	table.sort(list, function(a, b) return a.Name:lower() < b.Name:lower() end)
	return list
end

function PluginManager:Destroy()
	if self._destroyed then return end
	self._destroyed = true
	local names = {}
	for _, record in pairs(self.Loaded) do names[#names + 1] = record.Name end
	for _, name in ipairs(names) do self:Unload(name) end
end

return PluginManager
