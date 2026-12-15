-- Admin/Init: lifecycle-managed integrated entry point for the shared Admin engine.
local ctx = ...
local Parser = ctx.Require("Admin/Parser")
local CommandRoutes = ctx.Require("Admin/CommandRoutes")
local Registry = ctx.Require("Admin/Registry")
local Result = ctx.Require("Admin/Result")
local CommandEngine = ctx.Require("Admin/CommandEngine")
local CoreCommands = ctx.Require("Admin/Commands/Core")
local ModuleCommands = ctx.Require("Admin/Commands/Modules")
local ExtendedCommands = ctx.Require("Admin/Commands/Extended")
local ExpansionCommands = ctx.Require("Admin/Commands/Expansion")
local AdminPanel = ctx.Require("Admin/UI/Panel")
local CommandBrowser = ctx.Require("Admin/UI/CommandBrowser")
local ChatAdapter = ctx.Require("Admin/ChatAdapter")
local PluginManager = ctx.Require("Core/PluginManager")

local Admin = {}
Admin.Definition = {
	Name = "Admin",
	Description = "Jkrouzt Admin command runtime",
	Category = "Admin",
	Type = "Feature",
	DefaultState = true,
	Hidden = false,
	RequiredCapabilities = {},
	UI = { Control = "AdminCenter" },
}

Admin.Definition.Start = function(env)
	local jk, scope = env.Jkrouzt, env.Scope
	local config = (jk.Config.Admin or {})
	local registry = Registry.new()
	local expansionDefinitions = ExpansionCommands()
	for _, definitions in ipairs({ CoreCommands(), ModuleCommands(), ExtendedCommands(), expansionDefinitions }) do
		for _, definition in ipairs(definitions) do
			local ok, reason = registry:Register(definition)
			if not ok then error("cannot register Admin command: " .. tostring(reason), 0) end
		end
	end

	local engine = CommandEngine.new({
		Registry = registry,
		Parser = Parser,
		Result = Result,
		Prefix = jk.State:Get("settings.admin.prefix") or config.Prefix or ";",
		HistoryLimit = config.HistoryLimit or 50,
		Log = jk.Log:Tag("Admin"),
		State = jk.State,
		Runtime = jk,
	})
	local validPrefix, prefixError = engine:SetPrefix(engine.Prefix)
	if not validPrefix then
		local fallback = tostring(config.Prefix or ";")
		local fallbackOk = engine:SetPrefix(fallback)
		if not fallbackOk then engine:SetPrefix(";") end
		jk.Log:Warn("Admin", "saved command prefix was invalid; using '%s' (%s)", engine.Prefix, tostring(prefixError))
	end
	jk.State:Set("settings.admin.prefix", engine.Prefix)
	local previous = jk.Admin
	jk.Admin = {
		Version = "0.5.0",
		Status = "Running",
		Prefix = engine.Prefix,
		Registry = registry,
		Engine = engine,
		Result = Result,
		Execute = function(_, input)
			if CommandRoutes.IsBrowserAlias(input, engine.Prefix, Parser) then
				if jk.Admin and jk.Admin.CommandBrowser then jk.Admin.CommandBrowser.Open() end
				return Result.Success("Command browser opened. Selecting a row only copies its syntax; it never runs the command.", { Browser = true })
			end
			return engine:Execute(input)
		end,
		ListCommands = function(_, filter) return registry:List(filter) end,
		Categories = function() return registry:Categories() end,
		History = function() return engine:History() end,
		InputHistory = function(_, limit) return engine:InputHistory(limit) end,
		Normalize = function(_, input) return engine:Normalize(input) end,
		SetPrefix = function(_, value)
			local ok, result = engine:SetPrefix(value)
			if not ok then return false, result end
			jk.Admin.Prefix = engine.Prefix
			jk.State:Set("admin.prefix", engine.Prefix)
			jk.State:Set("settings.admin.prefix", engine.Prefix)
			return true, engine.Prefix
		end,
		Validate = function(_, input) return engine:Validate(input) end,
		Suggest = function(_, input, limit) return engine:Suggest(input, limit) end,
	}
	local browser, browserError = CommandBrowser.Mount(jk, jk.Admin, scope)
	if browser then jk.Admin.CommandBrowser = browser else jk.Log:Warn("Admin", "command browser unavailable: %s", tostring(browserError)) end
	scope:OnCleanup(function()
		if expansionDefinitions.Cleanup then pcall(expansionDefinitions.Cleanup) end
		engine:Destroy()
		if jk.Admin and jk.Admin.Engine == engine then jk.Admin = previous end
	end)
	local panelOk, panelOrError = pcall(function() return AdminPanel.Mount(env, jk.Admin, scope) end)
	if not panelOk then
		jk.Log:Warn("Admin", "Admin panel could not start: %s", tostring(panelOrError))
	end
	if config.ChatInput ~= false then
		local chatOk, chatConnected, chatMode = pcall(ChatAdapter.Attach, env, jk.Admin, scope)
		if chatOk and chatConnected then
			jk.Log:Info("Admin", "chat input connected via %s", tostring(chatMode))
		else
			local reason = chatOk and chatMode or chatConnected
			jk.Log:Warn("Admin", "chat input unavailable: %s", tostring(reason))
		end
	end
	jk.State:Set("admin.status", "Running")
	jk.State:Set("admin.prefix", engine.Prefix)
	if registry:Count() ~= 101 then error("command count invariant failed: expected 101 built-ins, got " .. tostring(registry:Count()), 0) end
	-- Plugins extend the shared Admin registry while preserving the core-command invariant.
	local pluginManager = PluginManager.new(jk, registry, jk.Log:Tag("Plugins"))
	jk.Plugins = pluginManager
	local pluginCommandOk, pluginCommandReason = registry:Register({
		Name = "plugin", Category = "Plugins",
		Description = "Manage trusted local Jkrouzt plugins: list, install, load, unload, remove.",
		Arguments = {
			{ Name = "action", Type = "string", Required = true },
			{ Name = "name", Type = "string", Required = false },
		},
		Execute = function(context, args)
			local action, name = tostring(args[1] or ""):lower(), args[2]
			if action == "list" then
				local loaded = pluginManager:List()
				if #loaded == 0 then return context.Result.Success("No plugins are currently loaded.", { Plugins = loaded }) end
				local lines = {}
				for _, item in ipairs(loaded) do lines[#lines + 1] = string.format("%s v%s (%d commands)", item.Name, item.Version, item.CommandCount) end
				return context.Result.Success(table.concat(lines, "\n"), { Plugins = loaded })
			end
			if action ~= "install" and action ~= "load" and action ~= "unload" and action ~= "remove" then
				return context.Result.Error("Usage: " .. engine.Prefix .. "plugin <list|install|load|unload|remove> [name]", "PLUGIN_USAGE")
			end
			if type(name) ~= "string" or name == "" then return context.Result.Error("Plugin name is required.", "PLUGIN_NAME_REQUIRED") end
			if action == "install" then
				local ok, result = pluginManager:Install(name)
				if not ok then return context.Result.Error(tostring(result), "PLUGIN_INSTALL_FAILED") end
				return context.Result.Success("Installed and enabled plugin " .. name .. ".", { Plugin = result })
			elseif action == "load" then
				local ok, result = pluginManager:Load(name)
				if not ok then return context.Result.Error(tostring(result), "PLUGIN_LOAD_FAILED") end
				return context.Result.Success("Loaded plugin " .. name .. ".", { Plugin = result })
			elseif action == "unload" then
				local ok, result = pluginManager:Unload(name)
				if not ok then return context.Result.Error(tostring(result), "PLUGIN_UNLOAD_FAILED") end
				return context.Result.Success(tostring(result))
			else
				local ok, result = pluginManager:Remove(name)
				if not ok then return context.Result.Error(tostring(result), "PLUGIN_REMOVE_FAILED") end
				return context.Result.Success(tostring(result))
			end
		end,
	})
	if not pluginCommandOk then error("cannot register plugin command: " .. tostring(pluginCommandReason), 0) end
	scope:OnCleanup(function()
		pluginManager:Destroy()
		if jk.Plugins == pluginManager then jk.Plugins = nil end
	end)
	pluginManager:LoadInstalled()
	jk.Log:Info("Admin", "v%s command engine ready (%d commands including plugin manager; prefix '%s')", jk.Admin.Version, registry:Count(), engine.Prefix)
end

Admin.Definition.Stop = function(env)
	local jk = env.Jkrouzt
	jk.State:Set("admin.status", "Stopped")
end

return Admin
