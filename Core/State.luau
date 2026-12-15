-- Core/State: single authoritative state tree addressed by dotted paths ("modules.Foo.enabled").
-- Subscriber callback signature: callback(newValue, oldValue, changedPath)
-- For subscribers on an ancestor of the changed path, oldValue is nil (only the changed leaf is tracked).
local State = {}
State.__index = State

local function split(path)
	local parts = {}
	if type(path) == "string" then
		for part in string.gmatch(path, "[^%.]+") do
			parts[#parts + 1] = part
		end
	end
	return parts
end

local function isPrefix(prefix, full)
	if #prefix > #full then
		return false
	end
	for i = 1, #prefix do
		if prefix[i] ~= full[i] then
			return false
		end
	end
	return true
end

function State.new(log)
	return setmetatable({ _root = {}, _subs = {}, _nextId = 0, _log = log }, State)
end

function State:Get(path)
	local node = self._root
	for _, key in ipairs(split(path)) do
		if type(node) ~= "table" then
			return nil
		end
		node = node[key]
	end
	return node
end

function State:Set(path, value)
	local parts = split(path)
	if #parts == 0 then
		error("State:Set requires a non-empty path", 2)
	end
	local old = self:Get(path)
	if old == value and type(value) ~= "table" then
		return false
	end

	-- Snapshot descendant/equal subscribers' old values before mutating.
	local pending = {}
	for _, sub in pairs(self._subs) do
		if isPrefix(parts, sub.parts) then
			pending[#pending + 1] = { sub = sub, old = self:Get(sub.path), kind = "inside" }
		elseif isPrefix(sub.parts, parts) then
			pending[#pending + 1] = { sub = sub, kind = "ancestor" }
		end
	end

	local node = self._root
	for i = 1, #parts - 1 do
		local key = parts[i]
		if type(node[key]) ~= "table" then
			node[key] = {}
		end
		node = node[key]
	end
	node[parts[#parts]] = value

	for _, item in ipairs(pending) do
		local sub = item.sub
		if self._subs[sub.id] then -- may have been disconnected by an earlier callback
			local new = self:Get(sub.path)
			if item.kind == "ancestor" then
				self:_fire(sub, new, nil, path)
			elseif new ~= item.old then
				self:_fire(sub, new, item.old, path)
			end
		end
	end
	return true
end

function State:Update(path, callback)
	return self:Set(path, callback(self:Get(path)))
end

function State:Subscribe(path, callback, options)
	self._nextId += 1
	local id = self._nextId
	local sub = { id = id, path = path, parts = split(path), callback = callback }
	self._subs[id] = sub
	if options and options.Immediate then
		self:_fire(sub, self:Get(path), nil, path)
	end
	return function()
		self._subs[id] = nil
	end
end

function State:_fire(sub, new, old, changedPath)
	local ok, err = pcall(sub.callback, new, old, changedPath)
	if not ok and self._log then
		self._log:Error("State", "subscriber for '%s' failed: %s", sub.path, tostring(err))
	end
end

function State:Clear()
	self._subs = {}
	self._root = {}
end

return State
