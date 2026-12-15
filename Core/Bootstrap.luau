-- Core/Bootstrap: deterministic boot order + re-execution (sentinel) handling.
-- Dependency graph (arrows = "requires"):
--   Loader -> Bootstrap -> {Defaults, Log, Capabilities, Services, State, Lifecycle, Registry, Runtime, Interface}
--   Services -> Capabilities      Registry -> Lifecycle, State, Capabilities
--   Interface(UI/*) -> public runtime API only      Games/* -> public runtime API only
local ctx = ...
local Require = ctx.Require

local Defaults = Require("Config/Defaults")
local Log = Require("Core/Log")
local Capabilities = Require("Core/Capabilities")
local Services = Require("Core/Services")
local State = Require("Core/State")
local Lifecycle = Require("Core/Lifecycle")
local Registry = Require("Features/Registry")
local Runtime = Require("Core/Runtime")
local Persistence = Require("Core/Persistence")
local UniverseLifecycle = Require("Core/UniverseLifecycle")
local StyleChooser = Require("Core/StyleChooser") -- sole active chooser; obsolete Intro.luau removed
local Sections = Require("Core/Sections")
local Navigation = Require("Core/Navigation")
local PluginSettings = Require("Core/PluginSettings")
local PluginUI = Require("Core/PluginUI")
local ThemeStore = Require("Core/ThemeStore")
local ThemeManager = Require("Core/ThemeManager")
local AssetResolver = Require("UI/AssetResolver")

local Bootstrap = {}

-- A runtime stuck in "Booting" longer than this is treated as dead (e.g. its thread was killed) and may be replaced.
local BOOT_STALL_SECONDS = 30

local function merge(base, override)
	local out = {}
	for key, value in pairs(base) do
		out[key] = type(value) == "table" and merge(value, {}) or value
	end
	for key, value in pairs(override or {}) do
		if type(value) == "table" and type(out[key]) == "table" then
			out[key] = merge(out[key], value)
		else
			out[key] = value
		end
	end
	return out
end

-- Loads Games/Universal and, if present, Games/<GameId>. Pack shape: { Name, Modules = { moduleDef, ... } }.
local function loadGamePacks(root, log)
	local packs = { "Games/Universal" }
	local okId, gameId = pcall(function()
		return game.GameId
	end)
	if okId and type(gameId) == "number" and gameId > 0 then
		packs[#packs + 1] = "Games/" .. tostring(gameId)
	end
	for index, path in ipairs(packs) do
		local ok, pack = ctx.TryRequire(path)
		if ok and type(pack) == "table" then
			for _, message in ipairs(pack.LoadErrors or {}) do
				log:Warn("Bootstrap", "%s: %s", path, tostring(message))
			end
			for _, def in ipairs(pack.Modules or {}) do
				local registered, err = root.Modules:Register(def)
				if not registered then
					log:Warn("Bootstrap", "%s: could not register module: %s", path, tostring(err))
				end
			end
			log:Info("Bootstrap", "loaded game pack %s", path)
		elseif index == 1 then
			log:Warn("Bootstrap", "universal pack failed: %s", tostring(pack))
		else
			log:Debug("Bootstrap", "no pack at %s", path)
		end
	end
end

function Bootstrap.Run()
	local config = merge(Defaults, ctx.Options.Config)
	local log = Log.new(config.LogLevel)
	local capabilities = Capabilities.new(log)
	AssetResolver.Configure(capabilities)
	local shared = capabilities:SharedEnv()

	-- Sentinel / re-execution strategy.
	local generation = 1
	local existing = shared.Jkrouzt
	if type(existing) == "table" then
		generation = (type(existing.Generation) == "number" and existing.Generation or 0) + 1
		local controller = existing.Runtime
		local status = type(controller) == "table" and controller.Status or nil
		if status == "Booting" then
			local startedAt = type(controller) == "table" and controller.StartedAt or nil
			if type(startedAt) == "number" and os.clock() - startedAt < BOOT_STALL_SECONDS then
				log:Warn("Bootstrap", "another instance is still booting; ignoring this execution")
				return existing
			end
			log:Warn("Bootstrap", "previous boot never finished; replacing it")
		end
		if status == "Running" and config.ReExecute == "ignore" then
			log:Info("Bootstrap", "runtime already running; ignoring re-execution")
			return existing
		end
		log:Info("Bootstrap", "replacing runtime generation %s", tostring(existing.Generation))
		if type(controller) == "table" and type(controller.Shutdown) == "function" then
			local ok, err = pcall(controller.Shutdown, controller)
			if not ok then
				log:Warn("Bootstrap", "previous runtime shutdown failed: %s", tostring(err))
			end
		end
		shared.Jkrouzt = nil
	end

	local root
	local state = State.new(log)
	local lifecycle = Lifecycle.new(log, function()
		return root
	end)
	local registry = Registry.new({
		Lifecycle = lifecycle,
		State = state,
		Capabilities = capabilities,
		Log = log,
	})
	root = Runtime.new({
		Config = config,
		Generation = generation,
		Log = log,
		State = state,
		Services = Services.new(capabilities, log),
		Capabilities = capabilities,
		Modules = registry,
	})
	shared.Jkrouzt = root -- publish early (Status = "Booting") so concurrent executions detect us

	local replaced = false
	local ok, err = xpcall(function()
		-- Saved settings load before any module registers, so modules and UI bind to restored values.
		if config.Persistence and config.Persistence.Enabled then
			root.Runtime:OnShutdown(Persistence.attach(root, log))
		end
		-- Classify this run before game modules register, so destination session context is available.
		local sessionLifecycle = UniverseLifecycle.Start(root, shared, log)
		root.SessionLifecycle = sessionLifecycle
		root.Runtime:OnShutdown(function() sessionLifecycle:Destroy() end)
		-- Plugin UI reads the same hex palettes used by the theme editor, including custom themes.
		ThemeStore.UsePalettes(ThemeManager.Palette)
		-- Security gateway: the single path by which source text becomes running code (plugins, and any future loader).
		-- Created after settings are restored so the saved mode and rules apply from the first request.
		root.Security = Require("Core/Security/Runtime").Create(root, root.Version)
		if config.UI.Enabled then
			local Interface = Require("UI/Interface")
			local registered, reason = registry:Register(Interface.Definition)
			if not registered then
				log:Warn("Bootstrap", "interface not registered: %s", tostring(reason))
			end
		end
		if config.Games.Enabled then
			loadGamePacks(root, log)
		end
		if config.Admin and config.Admin.Enabled then
			local Admin = Require("Admin/Init")
			local registered, reason = registry:Register(Admin.Definition)
			if not registered then
				log:Warn("Bootstrap", "Admin module not registered: %s", tostring(reason))
			end
		end
		-- Construct Phase 6 services only after persistence has restored State and all feature
		-- definitions (including the active game's pack and Admin) have been registered.
		local sections = Sections.new({ Log = log })
		local pluginSettings = PluginSettings.new(state, log)
		local pluginUI = PluginUI.new({
			State = state,
			Sections = sections,
			Settings = pluginSettings,
			Theme = function()
				local selection = ThemeStore.Resolve(state, log)
				if selection.Kind == "custom" and type(selection.Colors) == "table" then
					return selection.Colors
				end
				return ThemeManager.Palette(selection.Name) or ThemeManager.Palette("Default")
			end,
			ToColor = function(hex)
				local normalized = ThemeStore.NormalizeHex(hex)
				if not normalized then return nil end
				return Color3.fromRGB(
					tonumber(normalized:sub(2, 3), 16),
					tonumber(normalized:sub(4, 5), 16),
					tonumber(normalized:sub(6, 7), 16)
				)
			end,
			Notify = function(title, body, level)
				local ui = root.UI
				if ui and type(ui.Notify) == "function" then
					return ui:Notify(title, body, level or "Info", 4)
				end
				return false, "UI notifications unavailable"
			end,
			Awareness = function(pluginName, sectionId, detail)
				if not root.Awareness then return false end
				root.Awareness:Post("plugins", "callback:" .. tostring(sectionId), tostring(pluginName) .. " plugin error", "A plugin control failed (" .. tostring(detail) .. "). Review or unload the plugin in Settings > Plugins.", "Warning")
				return true
			end,
			AssetAvailable = function() return AssetResolver.Available() end,
			ResolveAsset = function(path) return AssetResolver.Resolve(path) end,
			Log = log,
		})

		local function syncBuiltinSections()
			local seen, categories = {}, {}
			for _, feature in ipairs(root.Modules:List({ Type = "Feature", IncludeHidden = false })) do
				local category = feature.Category
				if type(category) == "string" and category ~= "" and not seen[category] then
					seen[category] = true
					categories[#categories + 1] = category
				end
			end
			table.sort(categories)
			return Navigation.SyncBuiltins(sections, categories)
		end

		-- Keep built-in navigation records in step with later feature registration. Visibility
		-- lives only in Navigation preferences; it never changes Modules or feature lifecycle.
		local added, removed = syncBuiltinSections()
		log:Debug("Bootstrap", "synchronized built-in sections (added %d, removed %d)", added, removed)
		local unsubscribeSections = root.Modules:OnChange(function()
			local okSync, syncErr = pcall(syncBuiltinSections)
			if not okSync then
				log:Warn("Bootstrap", "built-in section synchronization failed: %s", tostring(syncErr))
			end
		end)

		local function buildNavigation(style)
			return Navigation.Build(sections:List(), Navigation.Read(state), style)
		end
		-- Publish the complete service set together so a failed constructor cannot expose a
		-- partially initialized Phase 6 runtime through the early Booting sentinel.
		root.Sections = sections
		root.PluginSettings = pluginSettings
		root.PluginUI = pluginUI
		root.Nav = buildNavigation
		root.Runtime:OnShutdown(unsubscribeSections)

		-- All source modules and definitions are now loaded/registered. Only UI activation waits
		-- for the intro to finish or be skipped and, on first run, for the initial style choice.
		if config.UI.Enabled then
			local function alive()
				return shared.Jkrouzt == root
			end
			local introOk, introStyle = pcall(StyleChooser.Run, config, state, capabilities, log, alive)
			if introOk and type(introStyle) == "string" and introStyle ~= "" then
				config.UI.Style = introStyle
			elseif not introOk then
				log:Warn("Bootstrap", "style chooser failed safely; continuing with configured style: %s", tostring(introStyle))
			end
		end
		-- A newer execution may have replaced this runtime while the chooser was open; activating now
		-- would create a second hub UI.
		if shared.Jkrouzt ~= root then
			log:Warn("Bootstrap", "runtime was replaced during startup; not activating")
			replaced = true
			root.Runtime:Shutdown()
			return
		end
		registry:Activate()
	end, function(e)
		return tostring(e) .. "\n" .. debug.traceback("", 2)
	end)

	if ok and replaced then
		return nil, "replaced by a newer execution"
	end
	if not ok then
		log:Error("Bootstrap", "boot failed, tearing down: %s", tostring(err))
		root.Runtime:Shutdown()
		if shared.Jkrouzt == root then
			shared.Jkrouzt = nil
		end
		return nil, err
	end

	root.Runtime:OnShutdown(function()
		if shared.Jkrouzt == root then
			shared.Jkrouzt = nil
		end
	end)
	root.Runtime.Status = "Running"

	local executor = select(2, capabilities:Get("Runtime"):Invoke("ExecutorName"))
	local available = {}
	for _, entry in ipairs(capabilities:Report()) do
		if entry.Available then
			available[#available + 1] = entry.Name
		end
	end
	log:Info(
		"Bootstrap",
		"v%s generation %d running (executor: %s; capabilities: %s)",
		config.Version,
		generation,
		tostring(executor),
		table.concat(available, ", ")
	)
	return root
end

return Bootstrap
