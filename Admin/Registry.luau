-- Admin/Registry: command metadata only; independent of UI and feature lifecycle.
local Registry = {}
Registry.__index = Registry

local function normalizeName(value)
	return type(value) == "string" and value:lower() or nil
end

local function formatNumber(value)
	if value == math.floor(value) then return tostring(math.floor(value)) end
	return tostring(value)
end

-- Usage text is derived from Arguments; there is no second source of truth.
-- Required arguments render as <name>, optional as [name]; numeric ranges render as name 16-200.
function Registry.Usage(command)
	local parts = { command.Name }
	for _, spec in ipairs(command.Arguments or {}) do
		local label = tostring(spec.Name or "arg")
		if spec.Type == "number" and spec.Min ~= nil and spec.Max ~= nil then
			label = label .. " " .. formatNumber(spec.Min) .. "-" .. formatNumber(spec.Max)
		elseif spec.Type == "boolean" then
			label = label .. " on/off"
		end
		parts[#parts + 1] = spec.Required and ("<" .. label .. ">") or ("[" .. label .. "]")
	end
	return table.concat(parts, " ")
end

local function describe(command)
	return {
		Name = command.Name, Aliases = table.clone(command.Aliases), Category = command.Category,
		Description = command.Description, Arguments = table.clone(command.Arguments),
		Permissions = table.clone(command.Permissions), Usage = Registry.Usage(command),
	}
end

-- Small bounded edit distance used only for "did you mean" hints.
local function distance(a, b)
	if a == b then return 0 end
	local la, lb = #a, #b
	if math.abs(la - lb) > 3 then return 99 end
	local previous = {}
	for j = 0, lb do previous[j] = j end
	for i = 1, la do
		local current = { [0] = i }
		for j = 1, lb do
			local cost = a:byte(i) == b:byte(j) and 0 or 1
			current[j] = math.min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
		end
		previous = current
	end
	return previous[lb]
end

function Registry.new()
	return setmetatable({ _commands = {}, _aliases = {}, _order = {}, _listeners = {} }, Registry)
end

function Registry:Subscribe(listener)
	if type(listener) ~= "function" then return function() end end
	self._listeners[#self._listeners + 1] = listener
	local active = true
	return function()
		if not active then return end; active = false
		for index = #self._listeners, 1, -1 do if self._listeners[index] == listener then table.remove(self._listeners, index) end end
	end
end
function Registry:_changed(kind, name)
	for _, listener in ipairs(table.clone(self._listeners)) do pcall(listener, kind, name) end
end

function Registry:Register(definition)
	if type(definition) ~= "table" then return false, "command definition must be a table" end
	local name = normalizeName(definition.Name)
	if not name or not name:match("^[%w_%-]+$") then
		return false, "command Name must contain only letters, digits, underscores or hyphens"
	end
	if type(definition.Execute) ~= "function" then return false, "command Execute must be a function" end
	if self._commands[name] or self._aliases[name] then return false, "command or alias already registered: " .. name end

	local aliases = {}
	for _, rawAlias in ipairs(definition.Aliases or {}) do
		local alias = normalizeName(rawAlias)
		if not alias or not alias:match("^[%w_%-]+$") then return false, "invalid alias for command " .. name end
		if alias == name or self._commands[alias] or self._aliases[alias] then
			return false, "command alias already registered: " .. tostring(alias)
		end
		aliases[#aliases + 1] = alias
	end

	local command = {
		Name = name,
		Aliases = aliases,
		Category = tostring(definition.Category or "General"),
		Description = tostring(definition.Description or ""),
		Arguments = definition.Arguments or {},
		Permissions = definition.Permissions or {},
		Availability = definition.Availability,
		Execute = definition.Execute,
	}
	self._commands[name] = command
	self._order[#self._order + 1] = name
	for _, alias in ipairs(aliases) do self._aliases[alias] = name end
	self:_changed("registered", name)
	return true, command
end

function Registry:Get(name)
	name = normalizeName(name)
	if not name then return nil end
	return self._commands[name] or self._commands[self._aliases[name] or ""]
end

-- Query matches command name, aliases, description and category (case-insensitive, plain text).
function Registry:List(filter)
	filter = filter or {}
	local needle = type(filter.Query) == "string" and filter.Query:lower() or nil
	if needle == "" then needle = nil end
	local output = {}
	for _, name in ipairs(self._order) do
		local command = self._commands[name]
		local matches = not filter.Category or command.Category == filter.Category
		if matches and needle then
			matches = command.Name:find(needle, 1, true) ~= nil
				or command.Description:lower():find(needle, 1, true) ~= nil
				or command.Category:lower():find(needle, 1, true) ~= nil
			if not matches then
				for _, alias in ipairs(command.Aliases) do
					if alias:find(needle, 1, true) then matches = true break end
				end
			end
		end
		if matches then output[#output + 1] = describe(command) end
	end
	table.sort(output, function(a, b)
		if a.Category ~= b.Category then return a.Category < b.Category end
		return a.Name < b.Name
	end)
	return output
end

-- Categories with command counts, sorted by name.
function Registry:Categories()
	local counts, output = {}, {}
	for _, name in ipairs(self._order) do
		local category = self._commands[name].Category
		if not counts[category] then counts[category] = 0; output[#output + 1] = category end
		counts[category] = counts[category] + 1
	end
	table.sort(output)
	local result = {}
	for _, category in ipairs(output) do result[#result + 1] = { Name = category, Count = counts[category] } end
	return result
end

-- Ranked completion candidates for a partial name: exact/prefix matches first (names before aliases), then substring.
function Registry:Suggest(partial, limit)
	partial = normalizeName(partial) or ""
	limit = limit or 6
	local ranked = {}
	for index, name in ipairs(self._order) do
		local command = self._commands[name]
		local rank, via
		if partial == "" then
			rank = 3
		elseif command.Name:sub(1, #partial) == partial then
			rank = command.Name == partial and 0 or 1
		else
			for _, alias in ipairs(command.Aliases) do
				if alias:sub(1, #partial) == partial then
					rank, via = 2, alias
					break
				end
			end
			if not rank and command.Name:find(partial, 1, true) then rank = 3 end
		end
		if rank then ranked[#ranked + 1] = { Rank = rank, Index = index, Command = command, Via = via } end
	end
	table.sort(ranked, function(a, b)
		if a.Rank ~= b.Rank then return a.Rank < b.Rank end
		if a.Command.Name ~= b.Command.Name then return a.Command.Name < b.Command.Name end
		return a.Index < b.Index
	end)
	local output = {}
	for _, item in ipairs(ranked) do
		if #output >= limit then break end
		local entry = describe(item.Command)
		entry.Via = item.Via
		output[#output + 1] = entry
	end
	return output
end

-- Closest registered names/aliases for a mistyped command (used for "Did you mean ...").
function Registry:Closest(name, limit)
	name = normalizeName(name)
	if not name or name == "" then return {} end
	limit = limit or 3
	local found, seen = {}, {}
	local function consider(candidate, command)
		local d = distance(name, candidate)
		local maxDistance = math.max(1, math.floor(#name / 3))
		if (d <= maxDistance or candidate:sub(1, #name) == name) and not seen[command.Name] then
			seen[command.Name] = true
			found[#found + 1] = { Name = command.Name, Distance = d }
		end
	end
	for _, commandName in ipairs(self._order) do
		local command = self._commands[commandName]
		consider(command.Name, command)
		for _, alias in ipairs(command.Aliases) do consider(alias, command) end
	end
	table.sort(found, function(a, b)
		if a.Distance ~= b.Distance then return a.Distance < b.Distance end
		return a.Name < b.Name
	end)
	local output = {}
	for index = 1, math.min(limit, #found) do output[index] = found[index].Name end
	return output
end

function Registry:Unregister(name)
	local normalized = normalizeName(name)
	if not normalized or not self._commands[normalized] then
		return false, "command is not registered"
	end
	local command = self._commands[normalized]
	self._commands[normalized] = nil
	for index = #self._order, 1, -1 do
		if self._order[index] == normalized then table.remove(self._order, index) end
	end
	for alias, owner in pairs(self._aliases) do
		if owner == normalized then self._aliases[alias] = nil end
	end
	self:_changed("unregistered", normalized)
	return true, command.Name
end

function Registry:Count()
	return #self._order
end

return Registry
