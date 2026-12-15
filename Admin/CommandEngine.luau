-- Admin/CommandEngine: shared execution path for command bar, panel and standalone adapter.
local Engine = {}
Engine.__index = Engine

local REDACTED = "••••"

local function argLabel(spec, index)
	return tostring(spec.Name or index)
end

local function validateArguments(command, args)
	local specs = command.Arguments or {}
	for index, spec in ipairs(specs) do
		local value = args[index]
		if value == nil then
			if spec.Required then return false, "missing argument: " .. argLabel(spec, index) end
		elseif spec.Type == "number" then
			local number = tonumber(value)
			if not number or number ~= number then return false, "argument '" .. argLabel(spec, index) .. "' must be a number" end
			if spec.Min and number < spec.Min then return false, "argument '" .. argLabel(spec, index) .. "' must be at least " .. spec.Min end
			if spec.Max and number > spec.Max then return false, "argument '" .. argLabel(spec, index) .. "' must be at most " .. spec.Max end
			args[index] = number
		elseif spec.Type == "boolean" then
			local normalized = tostring(value):lower()
			if normalized == "true" or normalized == "on" or normalized == "yes" then args[index] = true
			elseif normalized == "false" or normalized == "off" or normalized == "no" then args[index] = false
			else return false, "argument '" .. argLabel(spec, index) .. "' must be true or false" end
		end
	end
	return true
end

-- Arguments flagged Sensitive = true are masked in the stored history entry (never in what the command receives).
local function maskInput(prefix, command, tokens)
	local specs = command.Arguments or {}
	local any = false
	for _, spec in ipairs(specs) do if spec.Sensitive then any = true end end
	if not any then return nil end
	local parts = { prefix .. command.Name }
	for index, token in ipairs(tokens) do
		local spec = specs[index]
		if spec and spec.Sensitive then
			parts[#parts + 1] = REDACTED
		elseif token:find("%s") or token == "" then
			parts[#parts + 1] = '"' .. token:gsub('"', '\\"') .. '"'
		else
			parts[#parts + 1] = token
		end
	end
	return table.concat(parts, " ")
end

function Engine.new(deps)
	assert(type(deps) == "table", "Admin engine dependencies are required")
	assert(deps.Registry and type(deps.Registry.Get) == "function", "Admin command registry is required")
	assert(deps.Parser and type(deps.Parser.Parse) == "function", "Admin parser is required")
	assert(deps.Result and type(deps.Result.Error) == "function", "Admin result contract is required")
	return setmetatable({
		Registry = deps.Registry, Parser = deps.Parser, Result = deps.Result,
		Prefix = deps.Prefix or ";", Log = deps.Log, State = deps.State,
		Runtime = deps.Runtime, _listeners = {}, _history = {}, _historyLimit = deps.HistoryLimit or 50,
		_issued = 0, _destroyed = false,
	}, Engine)
end

function Engine:OnResult(listener)
	assert(type(listener) == "function", "listener must be a function")
	self._listeners[#self._listeners + 1] = listener
	local active = true
	return function()
		if not active then return end
		active = false
		local index = table.find(self._listeners, listener)
		if index then table.remove(self._listeners, index) end
	end
end

function Engine:_publish(result, raw, name, redactedInput)
	self._issued += 1
	result.Id = self._issued
	result.Input = redactedInput or raw
	result.Redacted = redactedInput ~= nil or nil
	result.Command = name
	result.Timestamp = os.clock()
	self._history[#self._history + 1] = result
	while #self._history > self._historyLimit do table.remove(self._history, 1) end
	if self.State then self.State:Set("admin.history", table.clone(self._history)) end
	for _, listener in ipairs(table.clone(self._listeners)) do pcall(listener, result) end
	return result
end

-- Interfaces that accept typed text (command bar, Command Center) add the prefix for the user.
-- Chat never calls this: a chat message without the prefix is ordinary chat and must not be treated as a command.
function Engine:Normalize(input)
	if type(input) ~= "string" then return "" end
	local trimmed = input:match("^%s*(.-)%s*$") or ""
	if trimmed == "" then return "" end
	local prefix = self.Prefix or ";"
	if prefix == "" then return trimmed end
	-- Normalize recalled entries from an older configured prefix and collapse accidental duplicates.
	local body = trimmed:gsub("^[%p]+", "")
	return prefix .. body
end

function Engine:SetPrefix(value)
	if type(value) ~= "string" then return false, "Prefix must be text." end
	local prefix = value:match("^%s*(.-)%s*$") or ""
	if #prefix < 1 or #prefix > 3 or not prefix:match("^[%p]+$") then
		return false, "Use 1–3 punctuation characters, without spaces or letters."
	end
	self.Prefix = prefix
	return true, prefix
end

function Engine:Execute(input)
	if self._destroyed then return self.Result.Error("Admin engine has been destroyed", "ENGINE_DESTROYED") end
	local parsed, parseError = self.Parser.Parse(input, self.Prefix)
	if not parsed then return self:_publish(self.Result.Error(parseError, "PARSE_ERROR"), input) end
	local command = self.Registry:Get(parsed.Name)
	if not command then
		local close = self.Registry.Closest and self.Registry:Closest(parsed.Name, 3) or {}
		local message = "Unknown command '" .. parsed.Name .. "'."
		if #close > 0 then
			local shown = {}
			for _, name in ipairs(close) do shown[#shown + 1] = self.Prefix .. name end
			message ..= " Did you mean " .. table.concat(shown, ", ") .. "?"
		end
		message ..= " Use " .. self.Prefix .. "help."
		return self:_publish(self.Result.Error(message, "UNKNOWN_COMMAND", { Suggestions = close }), input, parsed.Name)
	end
	local redacted = maskInput(self.Prefix, command, parsed.Args)
	if type(command.Availability) == "function" then
		local okAvailability, available, reason = pcall(command.Availability, self.Runtime)
		if not okAvailability or available ~= true then
			return self:_publish(self.Result.Error(okAvailability and (reason or "command unavailable") or tostring(available), "UNAVAILABLE"), input, command.Name, redacted)
		end
	end
	local argsOk, argsError = validateArguments(command, parsed.Args)
	if not argsOk then
		local usage = self.Prefix .. (self.Registry.Usage and self.Registry.Usage(command) or command.Name)
		return self:_publish(self.Result.Error(argsError .. ". Usage: " .. usage, "INVALID_ARGUMENT", { Usage = usage }), input, command.Name, redacted)
	end

	local context = {
		Prefix = self.Prefix, Runtime = self.Runtime, State = self.State,
		Registry = self.Registry, Result = self.Result, History = function() return self:History() end,
		ClearHistory = function() return self:ClearHistory() end,
	}
	local ok, value = xpcall(function() return command.Execute(context, parsed.Args) end, function(err)
		return tostring(err) .. "\n" .. debug.traceback("", 2)
	end)
	if not ok then
		if self.Log then self.Log:Error("Admin", "command '%s' failed: %s", command.Name, tostring(value)) end
		return self:_publish(self.Result.Error("Command failed. See runtime logs for details.", "EXECUTION_ERROR"), input, command.Name, redacted)
	end
	if not self.Result.Is(value) then
		value = self.Result.Success(value == nil and "Command completed." or tostring(value))
	end
	return self:_publish(value, input, command.Name, redacted)
end

-- Side-effect-free check of typed text: parse, resolve and validate arguments without running the command.
-- Availability is intentionally not evaluated here (it may read live game state); Execute still enforces it.
function Engine:Validate(input)
	local normalized = self:Normalize(input)
	if normalized == "" then return { Ok = false, Level = "idle", Code = "EMPTY", Message = "" } end
	local parsed, parseError = self.Parser.Parse(normalized, self.Prefix)
	if not parsed then return { Ok = false, Level = "error", Code = "PARSE_ERROR", Message = parseError } end
	local command = self.Registry:Get(parsed.Name)
	if not command then
		local close = self.Registry.Closest and self.Registry:Closest(parsed.Name, 3) or {}
		local message = "Unknown command '" .. parsed.Name .. "'."
		if #close > 0 then
			local shown = {}
			for _, name in ipairs(close) do shown[#shown + 1] = self.Prefix .. name end
			message ..= " Did you mean " .. table.concat(shown, ", ") .. "?"
		end
		return { Ok = false, Level = "error", Code = "UNKNOWN_COMMAND", Message = message, Suggestions = close }
	end
	local usage = self.Prefix .. (self.Registry.Usage and self.Registry.Usage(command) or command.Name)
	local ok, reason = validateArguments(command, table.clone(parsed.Args))
	if not ok then
		return { Ok = false, Level = "warning", Code = "INVALID_ARGUMENT", Message = reason, Command = command.Name, Usage = usage }
	end
	return { Ok = true, Level = "ok", Code = "READY", Message = usage, Command = command.Name, Usage = usage }
end

-- Completion candidates for typed text. Command names (and aliases) while the name is being typed,
-- then a single argument hint once a command is resolved. Entries with Insert == nil are hints, not actions.
function Engine:Suggest(input, limit)
	if type(input) ~= "string" then return {} end
	local text = input:match("^%s*(.*)$") or ""
	if self.Prefix ~= "" and text:sub(1, #self.Prefix) == self.Prefix then text = text:sub(#self.Prefix + 1) end
	if text == "" then return {} end
	local output = {}
	if not text:find("%s") then
		for _, entry in ipairs(self.Registry:Suggest(text, limit or 6)) do
			output[#output + 1] = {
				Kind = "Command", Command = entry.Name, Label = self.Prefix .. entry.Name, Insert = self.Prefix .. entry.Name .. " ",
				Description = entry.Description, Usage = self.Prefix .. entry.Usage, Category = entry.Category, Alias = entry.Via,
			}
		end
		return output
	end
	local name, rest = text:match("^(%S+)%s+(.*)$")
	local command = name and self.Registry:Get(name)
	if not command then return output end
	local used = 0
	for _ in rest:gmatch("%S+") do used += 1 end
	local index = rest:match("%s$") and used + 1 or math.max(used, 1)
	local spec = (command.Arguments or {})[index]
	if spec then
		local usage = self.Prefix .. self.Registry.Usage(command)
		output[1] = { Kind = "Argument", Command = command.Name, Label = argLabel(spec, index) .. (spec.Required and "" or " (optional)"), Usage = usage, Description = command.Description, Category = command.Category }
	end
	return output
end

-- Result history (shared across every interface; in-memory only, never written to settings).
function Engine:History()
	return table.clone(self._history)
end

-- Recent distinct inputs, oldest first, for Up/Down recall. Derived from History (no second store); redacted entries are skipped.
function Engine:InputHistory(limit)
	local seen, reversed = {}, {}
	for index = #self._history, 1, -1 do
		local item = self._history[index]
		if type(item.Input) == "string" and item.Input ~= "" and not item.Redacted and not seen[item.Input] then
			seen[item.Input] = true
			reversed[#reversed + 1] = item.Input
			if limit and #reversed >= limit then break end
		end
	end
	local output = {}
	for index = #reversed, 1, -1 do output[#output + 1] = reversed[index] end
	return output
end

function Engine:ClearHistory()
	table.clear(self._history)
	if self.State then self.State:Set("admin.history", {}) end
end

function Engine:Destroy()
	if self._destroyed then return end
	self._destroyed = true
	table.clear(self._listeners)
end

return Engine
