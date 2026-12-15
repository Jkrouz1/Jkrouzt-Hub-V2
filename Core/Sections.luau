-- Core/Sections: the central registry of top-level navigation sections, for built-in categories and plugin-contributed pages.
--
-- Concepts (see PLUGIN_API.md):
--   section   a top-level entry in the hub navigation (Home, a feature category, Settings, a plugin page)
--   page      what a section shows (built-in: the feature rows of that category; plugin: its controls)
--   control   an item inside a page, rendered by UI/Controls (renderer independent)
-- Identity is the section ID, never the display name. IDs look like "core.movement" or "<plugin>.<name>".
--
-- LIFECYCLE (execution state, kept separate from visibility; hiding a section never changes it):
--   registered   the definition is accepted and visible to navigation logic
--   enabled      Init succeeded (or none was declared); the section can be shown
--   disabled     switched off by the owner or user; no UI is kept, nothing is unregistered
--   failed       Init (or a render) raised; isolated, listed with the reason, can be retried with Enable
--   unregistered the record is removed and its Dispose/cleanups have run
-- "Rendered" is tracked per renderer instance (MarkRendered/ClearRendered) so a renderer rebuild can verify nothing stale remains.
-- Pure Lua/Luau common subset: no Roblox APIs, tested under plain Lua 5.3 in the offline development suite
local Sections = {}
Sections.__index = Sections

Sections.API_VERSION = 1
Sections.RESERVED = { core = true, jkrouzt = true, admin = true, settings = true, home = true, system = true }
Sections.STYLES = { Modern = true, Classic = true, Mobile = true, Desktop = true }
Sections.PINNED = { ["core.home"] = true, ["core.settings"] = true } -- always visible, never hideable (recovery access)

local ID_PATTERN = "^[a-z][a-z0-9_]*%.[a-z0-9_][a-z0-9_%.]*$"
local MAX_NAME, MAX_DESCRIPTION, MAX_ID = 32, 160, 64

local function trimText(value, limit)
	if type(value) ~= "string" then return nil end
	local clean = value:gsub("%c", " "):gsub("^%s+", ""):gsub("%s+$", "")
	if clean == "" or #clean > limit then return nil end
	return clean
end

function Sections.new(deps)
	deps = deps or {}
	return setmetatable({ _records = {}, _seq = 0, _listeners = {}, _log = deps.Log, _rendered = {} }, Sections)
end

function Sections.NamespaceOf(id)
	return type(id) == "string" and id:match("^([a-z][a-z0-9_]*)%.") or nil
end

-- Validates a definition without registering it. Returns a normalised copy or (nil, reason).
function Sections.Validate(def)
	if type(def) ~= "table" then return nil, "section definition must be a table" end
	local id = def.Id
	if type(id) ~= "string" or #id > MAX_ID or not id:match(ID_PATTERN) then
		return nil, "section Id must look like 'namespace.name' (lower-case letters, digits, underscores, dots; at most " .. MAX_ID .. " characters)"
	end
	local name = trimText(def.Name, MAX_NAME)
	if not name then return nil, "section Name must be 1-" .. MAX_NAME .. " characters of text" end
	local description = def.Description == nil and "" or trimText(def.Description, MAX_DESCRIPTION)
	if description == nil then return nil, "section Description must be text of at most " .. MAX_DESCRIPTION .. " characters" end
	if def.ApiVersion ~= nil and (type(def.ApiVersion) ~= "number" or def.ApiVersion ~= math.floor(def.ApiVersion) or def.ApiVersion < 1) then
		return nil, "ApiVersion must be a positive whole number"
	end
	if (def.ApiVersion or Sections.API_VERSION) > Sections.API_VERSION then
		return nil, "section needs UI API version " .. tostring(def.ApiVersion) .. " but this hub provides " .. Sections.API_VERSION
	end
	local styles = {}
	if def.Styles == nil then
		for style in pairs(Sections.STYLES) do styles[style] = true end
	else
		if type(def.Styles) ~= "table" or #def.Styles == 0 then return nil, "Styles must be a non-empty list such as { 'Modern', 'Mobile' }" end
		for _, style in ipairs(def.Styles) do
			if not Sections.STYLES[style] then return nil, "unknown style '" .. tostring(style) .. "' (use Modern, Classic, Mobile or Desktop)" end
			styles[style] = true
		end
	end
	if def.Order ~= nil and (type(def.Order) ~= "number" or def.Order ~= def.Order or def.Order < 0 or def.Order > 100000) then
		return nil, "Order must be a number between 0 and 100000"
	end
	for _, hook in ipairs({ "Init", "Dispose", "Render" }) do
		if def[hook] ~= nil and type(def[hook]) ~= "function" then return nil, hook .. " must be a function" end
	end
	if def.Icon ~= nil and (type(def.Icon) ~= "string" or #def.Icon > 40 or not def.Icon:match("^[%w%-_]+$")) then
		return nil, "Icon must be an icon name such as 'wrench'"
	end
	return {
		Id = id, Name = name, Description = description, Icon = def.Icon, Styles = styles, Order = def.Order,
		ApiVersion = def.ApiVersion or Sections.API_VERSION, Init = def.Init, Dispose = def.Dispose, Render = def.Render,
		Kind = def.Kind, Category = def.Category, Meta = def.Meta, Preset = def.Preset,
	}
end

function Sections:OnChange(listener)
	self._listeners[#self._listeners + 1] = listener
	return function()
		for index, existing in ipairs(self._listeners) do
			if existing == listener then table.remove(self._listeners, index) break end
		end
	end
end

function Sections:_notify(kind, id)
	for _, listener in ipairs({ table.unpack(self._listeners) }) do pcall(listener, kind, id) end
end

-- owner: "builtin" or "plugin:<plugin>". Plugin sections must live in the plugin's own namespace and may never use a reserved one,
-- so a plugin cannot impersonate or replace an official section. Returns (true, record) or (false, reason).
function Sections:Register(def, owner)
	local clean, reason = Sections.Validate(def)
	if not clean then return false, reason end
	if type(owner) ~= "string" or owner == "" then return false, "section owner is required" end
	local namespace = Sections.NamespaceOf(clean.Id)
	if owner == "builtin" then
		if namespace ~= "core" then return false, "built-in sections must use the 'core.' namespace" end
	else
		local pluginName = owner:match("^plugin:([%w_%-]+)$")
		if not pluginName then return false, "invalid section owner" end
		if Sections.RESERVED[namespace] then return false, "the namespace '" .. namespace .. "' is reserved for the hub" end
		local expected = pluginName:lower():gsub("%-", "_") -- plugin names allow hyphens; section namespaces cannot
		if namespace ~= expected then return false, "a plugin may only register sections in its own namespace ('" .. expected .. ".')" end
	end
	if self._records[clean.Id] then return false, "a section with the id '" .. clean.Id .. "' is already registered by " .. self._records[clean.Id].Owner end
	self._seq = self._seq + 1
	local record = { Id = clean.Id, Def = clean, Owner = owner, State = "registered", Seq = self._seq, Reason = nil, Disposed = false }
	self._records[clean.Id] = record
	self:_notify("registered", clean.Id)
	return true, record
end

function Sections:Get(id) return self._records[id] end

local function runHook(self, record, hook, ...)
	local fn = record.Def[hook]
	if not fn then return true end
	local ok, err = pcall(fn, ...)
	if not ok and self._log and self._log.Warn then self._log:Warn("Sections", "%s %s failed: %s", record.Id, hook, tostring(err)) end
	return ok, err
end

-- Runs Init (if any). On success the section is enabled; on failure it is isolated as 'failed' (the reason is kept) and nothing else is affected.
function Sections:Enable(id)
	local record = self._records[id]
	if not record then return false, "no such section" end
	if record.State == "enabled" then return true end
	local ok, err = runHook(self, record, "Init", { Id = id, Owner = record.Owner })
	if not ok then
		record.State, record.Reason = "failed", tostring(err)
		self:_notify("failed", id)
		return false, record.Reason
	end
	record.State, record.Reason, record.Disposed = "enabled", nil, false
	self:_notify("enabled", id)
	return true
end

local function dispose(self, record)
	if record.Disposed then return true end
	record.Disposed = true
	local ok, err = runHook(self, record, "Dispose", { Id = record.Id })
	self._rendered[record.Id] = nil
	return ok, err
end

-- Releases the section's resources (Dispose) and marks it disabled. A failing Dispose is contained: the section is still disabled.
function Sections:Disable(id)
	local record = self._records[id]
	if not record then return false, "no such section" end
	if record.State == "disabled" then return true end
	dispose(self, record)
	record.State = "disabled"
	self:_notify("disabled", id)
	return true
end

-- Removes the record. owner must match the registering owner (nobody can remove another owner's section). Dispose runs once.
function Sections:Unregister(id, owner)
	local record = self._records[id]
	if not record then return false, "no such section" end
	if owner ~= nil and record.Owner ~= owner then return false, "that section belongs to " .. record.Owner end
	if record.Owner == "builtin" and owner ~= "builtin" then return false, "built-in sections cannot be unregistered" end
	dispose(self, record)
	record.State = "unregistered"
	self._records[id] = nil
	self:_notify("unregistered", id)
	return true
end

-- Unregisters every section a plugin owns (used when the plugin unloads). Returns how many were removed.
function Sections:UnregisterOwner(owner)
	local ids = {}
	for id, record in pairs(self._records) do if record.Owner == owner then ids[#ids + 1] = id end end
	table.sort(ids)
	for _, id in ipairs(ids) do self:Unregister(id, owner) end
	return #ids
end

function Sections:SetFailed(id, reason)
	local record = self._records[id]
	if not record or record.State == "unregistered" then return false end
	record.State, record.Reason = "failed", tostring(reason)
	self:_notify("failed", id)
	return true
end

-- Per-renderer render tracking: a renderer reports what it has built so a rebuild/disable can prove nothing stale remains.
function Sections:MarkRendered(id, rendererId)
	if not self._records[id] then return false end
	self._rendered[id] = self._rendered[id] or {}
	self._rendered[id][rendererId] = true
	return true
end
function Sections:ClearRendered(rendererId)
	for id, set in pairs(self._rendered) do set[rendererId] = nil; if next(set) == nil then self._rendered[id] = nil end end
end
function Sections:RenderedCount(id)
	local n = 0
	for _ in pairs(self._rendered[id] or {}) do n = n + 1 end
	return n
end

-- Listing, in stable order: explicit Order, then registration sequence, then id. Filters: Owner, State, Style.
function Sections:List(filter)
	filter = filter or {}
	local out = {}
	for _, record in pairs(self._records) do
		if (not filter.Owner or record.Owner == filter.Owner)
			and (not filter.State or record.State == filter.State)
			and (not filter.Style or record.Def.Styles[filter.Style])
			and (not filter.NotState or record.State ~= filter.NotState) then
			out[#out + 1] = record
		end
	end
	table.sort(out, function(a, b)
		local oa, ob = a.Def.Order or 5000, b.Def.Order or 5000
		if oa ~= ob then return oa < ob end
		if a.Seq ~= b.Seq then return a.Seq < b.Seq end
		return a.Id < b.Id
	end)
	return out
end

function Sections:Count()
	local n = 0
	for _ in pairs(self._records) do n = n + 1 end
	return n
end

return Sections
