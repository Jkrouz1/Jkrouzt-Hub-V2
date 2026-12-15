-- Core/PluginUI: the documented Plugin UI API v2 for plugin-owned sections, pages, controls, and settings.
-- It is a thin, validating layer over what already exists: Core/Sections (identity and lifecycle), Core/PluginSettings (namespaced
-- persistence) and UI/Controls (the renderer-independent control factory used by all three styles). Plugin authors never reproduce
-- spacing, theme logic or control behaviour; they declare items and the hub renders them in the selected style.
--
-- IMPLEMENTED in API v1: Toggle, Button, Slider, Dropdown, TextInput, ColorPicker, Label, Heading; namespaced settings; theme tokens
-- (read-only copies); an optional plugin-owned visual preset (opt-in by the user, readability-checked, scoped to the plugin's page);
-- "custom" mode with a plugin render hook. NOT in v1 (so not exposed): Keybind and Checklist controls, status indicators, subpages.
--
-- Ownership and lifecycle: everything a plugin registers is owned by that plugin. Activating a section binds its controls to runtime
-- state and mirrors changes into the plugin's own validated settings; disposing it unsubscribes, clears that state and stops callbacks
-- (a callback can never outlive its section). Hiding a section in navigation does not dispose it. Registration is not trust: the
-- source of the plugin itself is reviewed by the security gateway when it is loaded.
-- Pure Lua/Luau common subset (no Roblox APIs); tested under plain Lua 5.3 in the offline development suite
local ctx = ...
local Sections = ctx.Require("Core/Sections")
local PluginSettings = ctx.Require("Core/PluginSettings")
local ThemeStore = ctx.Require("Core/ThemeStore")

local PluginUI = {}
PluginUI.__index = PluginUI

PluginUI.API_VERSION = 1
PluginUI.THEME_VERSION = 1
PluginUI.MAX_ITEMS = 60
PluginUI.TOKENS = { "Background", "Surface", "Surface2", "Surface3", "Surface4", "Text", "Muted", "Faint", "Accent", "AccentStrong", "AccentSoft", "AccentWash", "Border", "BorderSoft", "Success", "Danger", "Warning" }
PluginUI.PRESET_KEYS = { Accent = true, AccentStrong = true, AccentSoft = true, AccentWash = true, Surface = true, Surface2 = true, Surface3 = true, Surface4 = true, Border = true, BorderSoft = true, Text = true, Muted = true }
local VARIANTS = { Primary = true, Danger = true, Success = true, Ghost = true }
local PRESET_READABILITY = { { "Text", "Surface2", 4.5 }, { "Text", "Surface3", 4.5 }, { "Muted", "Surface2", 3 }, { "Accent", "Surface2", 2.5 } }

local function ident(value, limit) return type(value) == "string" and #value <= (limit or 32) and value:match("^[A-Za-z][A-Za-z0-9_]*$") ~= nil end
local function text(value, limit) return type(value) == "string" and #value <= limit and not value:find("%c") end

-- ------------------------------------------------------------ theme: read-only copies, plugin presets
local function frozen(source)
	local copy = {}
	for key, value in pairs(source) do copy[key] = value end
	return setmetatable({}, { __index = copy, __newindex = function() error("theme tokens are read-only", 2) end, __metatable = "locked", __pairs = function() return next, copy, nil end })
end
PluginUI.Frozen = frozen

-- Validates a preset definition; returns a clean copy or (nil, reason). colors: { Accent = "#RRGGBB", ... } (allow-listed keys only).
function PluginUI.ValidatePreset(preset)
	if type(preset) ~= "table" then return nil, "preset must be a table" end
	if not text(preset.name or "", 32) or (preset.name or "") == "" then return nil, "preset needs a name of 1-32 characters" end
	if type(preset.colors) ~= "table" then return nil, "preset needs a colors table" end
	local colors, count = {}, 0
	for key, value in pairs(preset.colors) do
		if not PluginUI.PRESET_KEYS[key] then return nil, "preset color '" .. tostring(key) .. "' is not allowed (allowed: surfaces, accents, borders, text)" end
		local hex = ThemeStore.NormalizeHex(value)
		if not hex then return nil, "preset color '" .. key .. "' must be #RRGGBB" end
		colors[key] = hex
		count = count + 1
	end
	if count == 0 then return nil, "preset has no colors" end
	return { name = preset.name, colors = colors }
end

-- Applies a preset on top of the current theme (hex maps). Never mutates its inputs. Refuses a result that would be hard to read.
-- Returns { Tokens = hex map, Applied = bool, Reason = string? }.
function PluginUI.DerivePreset(baseTokens, preset)
	local tokens = {}
	for key, value in pairs(baseTokens) do tokens[key] = value end
	if not preset then return { Tokens = tokens, Applied = false } end
	local merged = {}
	for key, value in pairs(tokens) do merged[key] = value end
	for key, value in pairs(preset.colors) do merged[key] = value end
	for _, check in ipairs(PRESET_READABILITY) do
		local ratio = ThemeStore.Contrast(merged[check[1]], merged[check[2]])
		if ratio and ratio < check[3] then
			return { Tokens = tokens, Applied = false, Reason = string.format("the '%s' preset would make %s on %s hard to read (%.1f:1, needs %s)", preset.name, check[1], check[2], ratio, check[3]) }
		end
	end
	return { Tokens = merged, Applied = true }
end

-- ------------------------------------------------------------ construction
-- deps: State, Sections (Core/Sections instance), Settings (Core/PluginSettings instance), Theme() -> hex token map, ToColor(hex) -> color,
--       Notify(title, body, level), Log
function PluginUI.new(deps)
	return setmetatable({ _d = deps, _plugins = {}, _themeListeners = {} }, PluginUI)
end

-- The renderer calls this after it rebuilt for a theme change, so plugins can refresh anything they drew themselves.
function PluginUI:ThemeChanged()
	for _, listener in ipairs({ table.unpack(self._themeListeners) }) do pcall(listener) end
end

function PluginUI:ForPlugin(pluginName)
	local ns = PluginSettings.Namespace(pluginName)
	if not ns then return nil, "invalid plugin name" end
	local deps = self._d
	local owner = "plugin:" .. pluginName
	local api = { Version = PluginUI.API_VERSION }
	local pluginState = { settings = nil, sections = {}, listeners = {} }
	self._plugins[pluginName] = pluginState

	local function warn(...) if deps.Log and deps.Log.Warn then deps.Log:Warn(...) end end

	-- ---- theme (read-only; plugins can never mutate the hub's theme tables)
	api.Theme = { Version = PluginUI.THEME_VERSION, Tokens = frozen(PluginUI.TOKENS) }
	function api.Theme.GetHex() return frozen(deps.Theme()) end
	function api.Theme.Get()
		local out = {}
		for key, hex in pairs(deps.Theme()) do out[key] = deps.ToColor and deps.ToColor(hex) or hex end
		return frozen(out)
	end
	function api.Theme.OnChanged(callback)
		if type(callback) ~= "function" then return nil, "callback must be a function" end
		self._themeListeners[#self._themeListeners + 1] = callback
		pluginState.listeners[#pluginState.listeners + 1] = callback
		return function()
			for index, existing in ipairs(self._themeListeners) do if existing == callback then table.remove(self._themeListeners, index) break end end
		end
	end

	-- Read-only access to packaged PNG assets. Paths are relative and cannot traverse outside Assets/.
	api.Assets = { Version = 1 }
	function api.Assets.Available()
		return deps.AssetAvailable and deps.AssetAvailable() == true or false
	end
	function api.Assets.Resolve(relativePath)
		if type(relativePath) ~= "string" or #relativePath > 160 or relativePath:sub(1, 1) == "/" or relativePath:find("\\", 1, true) or relativePath:find("..", 1, true) or not relativePath:lower():match("%.png$") or not relativePath:match("^[%w_/%-%.]+$") then
			return nil, "asset path must be a relative packaged PNG path"
		end
		if not deps.ResolveAsset then return nil, "asset resolver unavailable" end
		local ok, uri = pcall(deps.ResolveAsset, relativePath)
		if not ok then return nil, "asset lookup failed" end
		return uri, uri and nil or "asset is unavailable; provide a fallback"
	end

	-- ---- plugin settings (declared once per plugin; controls bind to keys by name)
	function api.DeclareSettings(spec)
		if pluginState.settings then return nil, "settings are already declared for this plugin" end
		local handle, reason = deps.Settings:Define(pluginName, spec)
		if not handle then return nil, reason end
		pluginState.settings = handle
		return handle
	end

	-- ---- sections
	function api.RegisterSection(def)
		if type(def) ~= "table" then return nil, "section definition must be a table" end
		local mode = def.mode == nil and "shared" or def.mode
		if mode ~= "shared" and mode ~= "custom" then return nil, "mode must be 'shared' or 'custom'" end
		if mode == "custom" and type(def.render) ~= "function" then return nil, "custom mode needs a render function" end
		if mode == "custom" and def.styles == nil then return nil, "custom mode must declare the styles it supports" end
		local preset
		if def.preset ~= nil then
			local reason
			preset, reason = PluginUI.ValidatePreset(def.preset)
			if not preset then return nil, reason end
		end
		local section = { Id = def.id, Mode = mode, Preset = preset, _items = {}, _ids = {}, _alive = false, _unsubs = {}, _errors = 0, _lastError = nil, _paths = {}, _suppress = false }
		local seq
		local function alive() return section._alive end
		local function safeCall(item, fn, ...)
			if type(fn) ~= "function" or not alive() then return end
			local ok, err = pcall(fn, ...)
			if not ok then
				section._errors = section._errors + 1
				section._lastError = tostring(err):sub(1, 200)
				warn("PluginUI", "%s: callback for '%s' failed: %s", tostring(section.Id), tostring(item and item.Id), section._lastError)
				if section._errors == 1 then
					local posted = false
					if deps.Awareness then local okPost, result = pcall(deps.Awareness, pluginName, section.Id, section._lastError); posted = okPost and result == true end
					if not posted and deps.Notify then pcall(deps.Notify, tostring(pluginName) .. " had an error", "A control in '" .. tostring(def.name) .. "' raised an error. The rest of the hub is unaffected.", "Warning") end
				end
			end
		end
		-- Validates a value against the CONTROL's own rules (the bound setting's rules are checked separately). Returns normalised value or nil, reason.
		local function validateItem(item, value)
			if item.Kind == "Toggle" then if type(value) ~= "boolean" then return nil, "expected true or false" end
			elseif item.Kind == "Slider" then if type(value) ~= "number" or value ~= value or value < item.Min or value > item.Max then return nil, "number outside min..max" end
			elseif item.Kind == "Dropdown" then if not item.Values[value] then return nil, "not one of the options" end
			elseif item.Kind == "TextInput" then if not text(value, item.MaxLength) then return nil, "expected text within maxLength" end
			elseif item.IsColor then
				local hex = ThemeStore.NormalizeHex(value)
				if not hex then return nil, "expected #RRGGBB" end
				return hex
			end
			return value
		end
		local function activate()
			local settings = pluginState.settings
			for _, item in ipairs(section._items) do
				if item.Stateful then
					local value = item.Default
					if item.Setting and settings then value = settings.Get(item.Setting) end
					item.Last = value
					deps.State:Set(item.Path, value)
				end
			end
			for _, item in ipairs(section._items) do
				if item.Stateful then
					section._unsubs[#section._unsubs + 1] = deps.State:Subscribe(item.Path, function()
						if section._suppress or not alive() then return end
						local value = deps.State:Get(item.Path)
						local normal, why = validateItem(item, value)
						local ok = normal ~= nil
						if ok and item.Setting and settings then ok, why = settings.Set(item.Setting, normal) end
						if not ok then
							safeCall(item, function() error(why, 0) end)
							section._suppress = true
							local fallback = item.Last
							if item.Setting and settings then fallback = settings.Get(item.Setting) end
							deps.State:Set(item.Path, fallback)
							section._suppress = false
							return
						end
						value = normal
						item.Last = value
						safeCall(item, item.Callback, value)
					end)
				end
			end
			section._alive = true
			safeCall(nil, def.onEnable)
		end
		local function deactivate()
			local wasAlive = section._alive
			section._alive = false -- callbacks stop first
			for _, unsubscribe in ipairs(section._unsubs) do pcall(unsubscribe) end
			section._unsubs = {}
			for _, item in ipairs(section._items) do if item.Stateful then deps.State:Set(item.Path, nil) end end
			deps.State:Set("runtime.pluginui." .. ns .. ".s" .. tostring(seq), nil)
			if wasAlive and type(def.onDisable) == "function" then pcall(def.onDisable) end
		end
		local ok, record = deps.Sections:Register({
			Id = def.id, Name = def.name, Icon = def.icon, Description = def.description, Styles = def.styles, Order = def.order, ApiVersion = def.apiVersion,
			Init = activate, Dispose = deactivate, Kind = "plugin", Preset = preset,
			Render = mode == "custom" and function(host, context) return def.render(host, context) end or nil,
		}, owner)
		if not ok then return nil, record end
		seq = record.Seq
		section.Record = record
		pluginState.sections[def.id] = section

		local function addItem(kind, spec, build)
			if type(spec) ~= "table" then return nil, "item definition must be a table" end
			if mode == "custom" then return nil, "custom-mode sections draw their own UI; items are for shared mode" end
			if #section._items >= PluginUI.MAX_ITEMS then return nil, "a section can hold at most " .. PluginUI.MAX_ITEMS .. " items" end
			if not ident(spec.id) then return nil, "item id must be a plain identifier (letters, digits, underscores)" end
			if section._ids[spec.id] then return nil, "an item with the id '" .. spec.id .. "' already exists in this section" end
			if spec.description ~= nil and not text(spec.description, 160) then return nil, "description must be text of at most 160 characters" end
			if spec.callback ~= nil and type(spec.callback) ~= "function" then return nil, "callback must be a function" end
			if kind ~= "Label" and kind ~= "Heading" and not (text(spec.label or "", 60) and spec.label and spec.label ~= "") then return nil, "label must be 1-60 characters of text" end
			local item, reason = build(spec)
			if not item then return nil, reason end
			item.Id, item.Kind, item.Label, item.Description, item.Callback = spec.id, kind, spec.label, spec.description, spec.callback
			item.Invoke = function(...) safeCall(item, item.Callback, ...) end
			if item.Stateful then item.Path = "runtime.pluginui." .. ns .. ".s" .. seq .. "." .. spec.id end
			if spec.setting ~= nil then
				local settings = pluginState.settings
				if not settings then return nil, "declare settings with api.DeclareSettings before binding a control to one" end
				local rule = ident(spec.setting) and settings.Schema()[spec.setting]
				if not rule then return nil, "setting '" .. tostring(spec.setting) .. "' is not declared" end
				if not item.SettingTypes[rule.Type] then return nil, "setting '" .. spec.setting .. "' has type " .. rule.Type .. " which does not fit a " .. kind end
				item.Setting = spec.setting
				local value = settings.Get(spec.setting)
				item.Default = value
			end
			section._items[#section._items + 1] = item
			section._ids[spec.id] = item
			return true
		end

		local handle = { Id = def.id, Name = def.name, Mode = mode }
		local function numberIn(value, low, high) return type(value) == "number" and value == value and value >= low and value <= high end
		function handle:AddToggle(spec)
			return addItem("Toggle", spec, function(s)
				if s.default ~= nil and type(s.default) ~= "boolean" then return nil, "default must be true or false" end
				return { Stateful = true, Default = s.default == true, SettingTypes = { boolean = true }, Control = { Control = "Toggle" } }
			end)
		end
		function handle:AddButton(spec)
			return addItem("Button", spec, function(s)
				if s.variant ~= nil and not VARIANTS[s.variant] then return nil, "variant must be Primary, Danger, Success or Ghost" end
				if s.confirm ~= nil and type(s.confirm) ~= "boolean" and not text(s.confirm, 40) then return nil, "confirm must be true or a short text" end
				return { Stateful = false, SettingTypes = {}, Control = { Control = "Button", Label = s.buttonLabel or s.label, Variant = s.variant, Confirm = s.confirm and true or nil, ConfirmLabel = type(s.confirm) == "string" and s.confirm or nil } }
			end)
		end
		function handle:AddSlider(spec)
			return addItem("Slider", spec, function(s)
				if not (numberIn(s.min, -1e9, 1e9) and numberIn(s.max, -1e9, 1e9) and s.min < s.max) then return nil, "slider needs numeric min < max" end
				local step = s.step == nil and 1 or s.step
				if not numberIn(step, 1e-6, 1e9) then return nil, "step must be a positive number" end
				local default = s.default == nil and s.min or s.default
				if not numberIn(default, s.min, s.max) then return nil, "default must be within min..max" end
				if s.decimals ~= nil and not numberIn(s.decimals, 0, 4) then return nil, "decimals must be 0-4" end
				if s.suffix ~= nil and not text(s.suffix, 8) then return nil, "suffix must be at most 8 characters" end
				return { Stateful = true, Default = default, Min = s.min, Max = s.max, SettingTypes = { number = true }, Control = { Control = "Slider", Minimum = s.min, Maximum = s.max, Step = step, Decimals = s.decimals, Suffix = s.suffix, ShowValue = true } }
			end)
		end
		function handle:AddDropdown(spec)
			return addItem("Dropdown", spec, function(s)
				if type(s.options) ~= "table" or #s.options == 0 or #s.options > 64 then return nil, "dropdown needs 1-64 options" end
				local options, values = {}, {}
				for _, option in ipairs(s.options) do
					local label, value
					if type(option) == "string" then label, value = option, option
					elseif type(option) == "table" and type(option.label) == "string" and type(option.value) == "string" then label, value = option.label, option.value end
					if not label or #label > 40 or #value > 40 or label:find("%c") or value:find("%c") then return nil, "options must be short strings or { label, value } pairs" end
					options[#options + 1] = { Label = label, Value = value }
					values[value] = true
				end
				local default = s.default == nil and options[1].Value or s.default
				if not values[default] then return nil, "default must be one of the option values" end
				return { Stateful = true, Default = default, SettingTypes = { enum = true, string = true }, Control = { Control = "Dropdown", Options = options }, Values = values }
			end)
		end
		function handle:AddTextInput(spec)
			return addItem("TextInput", spec, function(s)
				local limit = s.maxLength == nil and 100 or s.maxLength
				if not numberIn(limit, 1, 200) or limit ~= math.floor(limit) then return nil, "maxLength must be a whole number from 1 to 200" end
				local default = s.default == nil and "" or s.default
				if not text(default, limit) then return nil, "default must be text within maxLength" end
				if s.placeholder ~= nil and not text(s.placeholder, 60) then return nil, "placeholder must be at most 60 characters" end
				return { Stateful = true, Default = default, SettingTypes = { string = true }, MaxLength = limit, Control = { Control = "TextInput", Placeholder = s.placeholder, MaxLength = limit } }
			end)
		end
		function handle:AddColorPicker(spec)
			return addItem("ColorPicker", spec, function(s)
				local default = ThemeStore.NormalizeHex(s.default == nil and "#FFFFFF" or s.default)
				if not default then return nil, "default must be a #RRGGBB color" end
				return { Stateful = true, Default = default, SettingTypes = { string = true }, IsColor = true, Control = { Control = "ColorPicker", Presets = false } }
			end)
		end
		function handle:AddLabel(spec)
			return addItem("Label", spec, function(s)
				if not text(s.text or "", 200) or (s.text or "") == "" then return nil, "label needs text of at most 200 characters" end
				return { Stateful = false, SettingTypes = {}, Text = s.text, Control = { Control = "Label" } }
			end)
		end
		function handle:AddHeading(spec)
			return addItem("Heading", spec, function(s)
				if not text(s.text or "", 60) or (s.text or "") == "" then return nil, "heading needs text of at most 60 characters" end
				return { Stateful = false, SettingTypes = {}, Text = s.text, Control = { Control = "Label", Bold = true } }
			end)
		end

		-- value access (plugin-initiated changes do not fire the item's callback)
		function handle:GetValue(id)
			local item = section._ids[id]
			if not item or not item.Stateful then return nil, "no such value" end
			if section._alive then return deps.State:Get(item.Path) end
			if item.Setting and pluginState.settings then return pluginState.settings.Get(item.Setting) end
			return item.Default
		end
		function handle:SetValue(id, value)
			local item = section._ids[id]
			if not item or not item.Stateful then return false, "no such value" end
			local normal, why = validateItem(item, value)
			if normal == nil then return false, why end
			if item.Setting and pluginState.settings then
				local ok, err = pluginState.settings.Set(item.Setting, normal)
				if not ok then return false, err end
			end
			item.Last = normal
			if section._alive then
				section._suppress = true
				deps.State:Set(item.Path, normal)
				section._suppress = false
			end
			return true
		end
		function handle:Items()
			local out = {}
			for _, item in ipairs(section._items) do out[#out + 1] = { Id = item.Id, Kind = item.Kind, Label = item.Label, Setting = item.Setting } end
			return out
		end
		function handle:Errors() return { Count = section._errors, Last = section._lastError } end
		function handle:Enable() return deps.Sections:Enable(def.id) end
		function handle:Disable() return deps.Sections:Disable(def.id) end
		function handle:Remove()
			local removed = deps.Sections:Unregister(def.id, owner)
			pluginState.sections[def.id] = nil
			return removed
		end
		function handle:IsActive() return section._alive end
		function handle:Describe() return { Id = def.id, Mode = mode, Items = #section._items, State = section.Record.State, Preset = preset and preset.name or nil, Styles = def.styles } end
		section.Handle = handle
		-- internal view for the page renderer (not part of the public handle)
		section.PageModel = function()
			return { Id = def.id, Name = def.name, Mode = mode, Items = section._items, Alive = section._alive, Preset = preset }
		end
		return handle
	end

	function api.UnregisterSection(id)
		local section = pluginState.sections[id]
		if not section then return false, "no such section" end
		pluginState.sections[id] = nil
		return deps.Sections:Unregister(id, owner)
	end
	-- Internal manager view used to activate all sections only after plugin Init succeeds.
	function api._sectionIds()
		local ids = {}
		for id in pairs(pluginState.sections) do ids[#ids + 1] = id end
		table.sort(ids)
		return ids
	end

	-- Everything this plugin registered, torn down (used when the plugin unloads). Settings data is NOT deleted.
	function api.Teardown()
		deps.Sections:UnregisterOwner(owner)
		deps.State:Set("runtime.pluginui." .. ns, nil)
		for _, listener in ipairs(pluginState.listeners) do
			for index, existing in ipairs(self._themeListeners) do if existing == listener then table.remove(self._themeListeners, index) break end end
		end
		pluginState.sections, pluginState.listeners = {}, {}
	end

	-- internal: lets the page renderer reach a section's model by id
	function api._model(id) local section = pluginState.sections[id]; return section and section.PageModel() end
	function api._settings() return pluginState.settings end
	return api
end

-- Resolves the theme a plugin PAGE should use: the hub theme, or the hub theme plus the plugin's own preset when the user has opted
-- in and the result stays readable. Returns { Tokens, Applied, Reason, Available } and never changes the hub theme.
function PluginUI:ResolvePageTheme(pluginName, model)
	local base = self._d.Theme()
	local preset = model and model.Preset
	local settings = self._plugins[pluginName] and self._plugins[pluginName].settings
	local optedIn = settings and settings.GetPreset() or false
	local result = PluginUI.DerivePreset(base, (optedIn and preset) or nil)
	result.Available = preset ~= nil
	result.OptedIn = optedIn
	return result
end

function PluginUI:SetPreset(pluginName, enabled)
	local state = self._plugins[pluginName]
	if not state or not state.settings then return false, "plugin has no declared settings" end
	return state.settings.SetPreset(enabled)
end

function PluginUI:GetPreset(pluginName)
	local state = self._plugins[pluginName]
	return state ~= nil and state.settings ~= nil and state.settings.GetPreset() == true
end

function PluginUI:GetPageModel(id)
	local record = self._d.Sections:Get(id)
	if not record or type(record.Owner) ~= "string" then return nil end
	local pluginName = record.Owner:match("^plugin:(.+)$")
	local plugin = pluginName and self._plugins[pluginName]
	local section = plugin and plugin.sections[id]
	return section and section.PageModel() or nil
end

function PluginUI:FailPage(id, reason)
	return self._d.Sections:SetFailed(id, reason)
end

return PluginUI
