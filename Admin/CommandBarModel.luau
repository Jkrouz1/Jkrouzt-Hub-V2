-- Admin/CommandBarModel: presentation-neutral input model shared by the F4 command bar and the Command Center.
-- It owns only per-interface typing state (history cursor and draft). Commands, validation, suggestions and
-- execution always come from the shared engine through jk.Admin; this module never executes anything itself.
local Model = {}
Model.__index = Model

-- getAdmin: function returning the live jk.Admin table (or nil while Admin is starting/stopped).
function Model.new(getAdmin)
	assert(type(getAdmin) == "function", "CommandBarModel requires an admin getter")
	return setmetatable({ _get = getAdmin, _cursor = 0, _draft = "", _lastSet = nil }, Model)
end

function Model:Admin()
	local ok, admin = pcall(self._get)
	if ok and type(admin) == "table" and type(admin.Execute) == "function" then return admin end
	return nil
end

function Model:Prefix()
	local admin = self:Admin()
	return admin and admin.Prefix or ";"
end

function Model:Prompt()
	return self:Prefix()
end

function Model:EnsurePrefix(text)
	local admin = self:Admin()
	if type(text) ~= "string" or text:match("^%s*$") then return self:Prompt() end
	if admin and type(admin.Normalize) == "function" then return admin:Normalize(text) end
	local prefix = self:Prefix()
	return prefix .. (text:gsub("^%s*[%p]+", ""))
end

function Model:IsPromptOnly(text)
	return type(text) ~= "string" or text:match("^%s*$") ~= nil or self:EnsurePrefix(text) == self:Prompt()
end

function Model:Suggestions(text, limit)
	local admin = self:Admin()
	if not admin or type(admin.Suggest) ~= "function" then return {} end
	local ok, list = pcall(admin.Suggest, admin, text, limit)
	return ok and type(list) == "table" and list or {}
end

function Model:Validate(text)
	local admin = self:Admin()
	if not admin or type(admin.Validate) ~= "function" then return { Ok = false, Level = "idle", Code = "UNAVAILABLE", Message = "" } end
	local ok, value = pcall(admin.Validate, admin, text)
	if ok and type(value) == "table" then return value end
	return { Ok = false, Level = "idle", Code = "UNAVAILABLE", Message = "" }
end

-- Recent distinct inputs, newest first (for chips). Redacted entries are never returned.
function Model:Recent(limit)
	local admin = self:Admin()
	if not admin or type(admin.InputHistory) ~= "function" then return {} end
	local ok, entries = pcall(admin.InputHistory, admin, 20)
	if not ok or type(entries) ~= "table" then return {} end
	local output = {}
	for index = #entries, 1, -1 do
		if #output >= (limit or 5) then break end
		output[#output + 1] = entries[index]
	end
	return output
end

local function commonPrefix(names)
	local prefix = names[1] or ""
	for index = 2, #names do
		local name = names[index]
		local length = 0
		while length < #prefix and length < #name and prefix:sub(length + 1, length + 1) == name:sub(length + 1, length + 1) do
			length += 1
		end
		prefix = prefix:sub(1, length)
	end
	return prefix
end

-- Tab completion. Returns the new text, or nil when there is nothing useful to insert.
function Model:Complete(text)
	local suggestions = self:Suggestions(text, 12)
	local names = {}
	for _, item in ipairs(suggestions) do
		if item.Kind == "Command" then names[#names + 1] = item.Command end
	end
	if #names == 0 then return nil end
	local prefix = self:Prefix()
	if #names == 1 then return self:EnsurePrefix(prefix .. names[1] .. " ") end
	local typed = (text:match("^%s*(.-)%s*$") or ""):lower()
	if prefix ~= "" and typed:sub(1, #prefix) == prefix then typed = typed:sub(#prefix + 1) end
	local common = commonPrefix(names)
	if #common > #typed then return self:EnsurePrefix(prefix .. common) end
	return nil
end

-- History navigation. Previous/Next return the text to show, or nil when there is nothing to recall.
function Model:Previous(currentText)
	local admin = self:Admin()
	if not admin or type(admin.InputHistory) ~= "function" then return nil end
	local okEntries, entries = pcall(admin.InputHistory, admin, 50)
	if not okEntries or type(entries) ~= "table" or #entries == 0 then return nil end
	if self._cursor == 0 then self._draft = currentText or "" end
	self._cursor = math.min(#entries, self._cursor + 1)
	self._lastSet = self:EnsurePrefix(entries[#entries - self._cursor + 1])
	return self._lastSet
end

function Model:Next()
	if self._cursor == 0 then return nil end
	local admin = self:Admin()
	local entries = {}
	if admin and type(admin.InputHistory) == "function" then
		local ok, value = pcall(admin.InputHistory, admin, 50)
		if ok and type(value) == "table" then entries = value end
	end
	self._cursor = math.max(0, self._cursor - 1)
	if self._cursor == 0 or #entries == 0 then
		self._cursor = 0
		self._lastSet = self:EnsurePrefix(self._draft)
	else
		self._lastSet = self:EnsurePrefix(entries[#entries - self._cursor + 1])
	end
	return self._lastSet
end

-- Call when the text box changes. Typing something other than a recalled entry restarts navigation.
function Model:OnTextChanged(text)
	if text ~= self._lastSet then
		self._cursor = 0
		self._lastSet = nil
	end
end

function Model:Reset()
	self._cursor, self._draft, self._lastSet = 0, "", nil
end

-- Normalizes (adds the prefix for typed text) and sends to the shared engine. Returns the published result, or nil for blank input.
function Model:Submit(text)
	local admin = self:Admin()
	if type(text) ~= "string" or text:match("^%s*$") then return nil end
	if not admin then return nil, "Admin runtime is unavailable." end
	local normalized = type(admin.Normalize) == "function" and admin:Normalize(text) or text
	self:Reset()
	local ok, result = pcall(admin.Execute, admin, normalized)
	if not ok then return nil, "Command could not be submitted: " .. tostring(result) end
	return result
end

return Model
