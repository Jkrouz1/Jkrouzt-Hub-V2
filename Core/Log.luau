-- Core/Log: leveled logging with bounded history and listeners.
local Log = {}
Log.__index = Log

local LEVELS = { Debug = 1, Info = 2, Warn = 3, Error = 4 }
local HISTORY_LIMIT = 200

function Log.new(minLevel)
	return setmetatable({
		_min = LEVELS[minLevel] or LEVELS.Info,
		_history = {},
		_listeners = {},
	}, Log)
end

function Log:_emit(level, tag, message, ...)
	local text = tostring(message)
	if select("#", ...) > 0 then
		local ok, formatted = pcall(string.format, text, ...)
		text = ok and formatted or (text .. " (log format error)")
	end
	local entry = { Level = level, Tag = tag, Message = text, Time = os.clock() }
	local history = self._history
	history[#history + 1] = entry
	if #history > HISTORY_LIMIT then
		table.remove(history, 1)
	end
	for _, listener in ipairs({ table.unpack(self._listeners) }) do
		pcall(listener, entry)
	end
	if LEVELS[level] >= self._min then
		local line = string.format("[Jkrouzt][%s][%s] %s", level, tag, text)
		if LEVELS[level] >= LEVELS.Warn then
			warn(line)
		else
			print(line)
		end
	end
end

for level in pairs(LEVELS) do
	Log[level] = function(self, tag, message, ...)
		self:_emit(level, tag, message, ...)
	end
end

-- Returns a logger bound to a tag: tagged:Info("message %s", x)
function Log:Tag(tag)
	local parent = self
	local tagged = {}
	for level in pairs(LEVELS) do
		tagged[level] = function(_, message, ...)
			parent:_emit(level, tag, message, ...)
		end
	end
	return tagged
end

function Log:Subscribe(listener)
	self._listeners[#self._listeners + 1] = listener
	return function()
		local i = table.find(self._listeners, listener)
		if i then
			table.remove(self._listeners, i)
		end
	end
end

function Log:GetHistory()
	return { table.unpack(self._history) }
end

return Log
