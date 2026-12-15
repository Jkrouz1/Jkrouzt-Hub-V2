-- Core/Awareness: a small, user-controllable notice manager. Everything that wants to tell the user something about the hub's
-- own health (settings could not be saved, a theme was repaired, icons are missing, an effect was stopped, a security event)
-- goes through Post, which makes sure it is:
--   * actionable   - the caller supplies what happened and what to do next;
--   * non-intrusive - de-duplicated per (category, key) for a cooldown, rate limited, and never repeated while ignored;
--   * user-controllable - a master switch and one switch per category (settings.awareness.*), all persisted by the existing
--     settings system. Suppressed notices are still kept in a short log the user can read in Settings.
-- Pure logic over a State-like object and an injected sink, so it is testable without Roblox.
--   settings.awareness.enabled        bool, default true       settings.awareness.<category>   bool, default per category
local Awareness = {}
Awareness.__index = Awareness

Awareness.Categories = {
	{ Id = "persistence", Label = "Settings saving and recovery", Default = true },
	{ Id = "theme", Label = "Theme problems", Default = true },
	{ Id = "assets", Label = "Missing icons and textures", Default = true },
	{ Id = "effects", Label = "Effects that were stopped", Default = true },
	{ Id = "security", Label = "Security events", Default = true },
	{ Id = "plugins", Label = "Plugin pages and callbacks", Default = true },
	{ Id = "environment", Label = "Scene readability hints (heuristic)", Default = false },
}
local CATEGORY = {}
for _, category in ipairs(Awareness.Categories) do
	CATEGORY[category.Id] = category
end

Awareness.LOG_SIZE = 30
Awareness.COOLDOWN = 900        -- seconds before the same (category, key) can be shown again
Awareness.RATE_WINDOW = 60
Awareness.RATE_LIMIT = 4        -- ordinary notices shown per window
Awareness.URGENT_LIMIT = 8      -- security-style notices per window
Awareness.MAX_TEXT = 300

local LEVELS = { Info = true, Success = true, Warning = true, Error = true }
local BASE = "settings.awareness"

local function flag(state, key, default)
	local value = state:Get(BASE .. "." .. key)
	if type(value) == "boolean" then
		return value
	end
	return default
end

-- deps: State, Notify(title, body, level, seconds) -> any, Now() -> seconds
function Awareness.new(deps)
	return setmetatable({ _d = deps, _log = {}, _lastShown = {}, _window = {}, _urgentWindow = {}, _index = {} }, Awareness)
end

function Awareness:MasterEnabled()
	return flag(self._d.State, "enabled", true)
end

function Awareness:IsEnabled(category)
	local info = CATEGORY[category]
	if not info then
		return false
	end
	return self:MasterEnabled() and flag(self._d.State, category, info.Default)
end

-- Raw (saved or default) value of a category switch, independent of the master switch; for the settings UI.
function Awareness:CategoryValue(category)
	local info = CATEGORY[category]
	return info and flag(self._d.State, category, info.Default) or false
end

function Awareness:SetEnabled(category, value)
	if type(value) ~= "boolean" then
		return false
	end
	if category == "enabled" or CATEGORY[category] then
		self._d.State:Set(BASE .. "." .. category, value)
		return true
	end
	return false
end

local function clip(text)
	text = tostring(text == nil and "" or text):gsub("%c", " ")
	if #text > Awareness.MAX_TEXT then
		text = text:sub(1, Awareness.MAX_TEXT - 3) .. "..."
	end
	return text
end

local function admit(window, now, limit)
	local kept = {}
	for _, at in ipairs(window) do
		if now - at < Awareness.RATE_WINDOW then
			kept[#kept + 1] = at
		end
	end
	for index = #window, 1, -1 do window[index] = nil end
	for index, at in ipairs(kept) do window[index] = at end
	if #window >= limit then
		return false
	end
	window[#window + 1] = now
	return true
end

-- options: Cooldown (seconds), Urgent (bool), Seconds (display time)
-- Returns "shown" | "master_off" | "category_off" | "duplicate" | "rate_limited" | "no_sink" | "error".
function Awareness:Post(category, key, title, body, level, options)
	options = options or {}
	local now = self._d.Now()
	if not CATEGORY[category] then
		return "category_off"
	end
	level = LEVELS[level] and level or "Info"
	local id = category .. ":" .. tostring(key)
	local why
	if not self:MasterEnabled() then
		why = "master_off"
	elseif not self:IsEnabled(category) then
		why = "category_off"
	else
		local last = self._lastShown[id]
		if last and now - last < (options.Cooldown or Awareness.COOLDOWN) then
			local existing = self._index[id]
			if existing then
				existing.Suppressed = existing.Suppressed + 1
			end
			return "duplicate"
		end
		if not admit(options.Urgent and self._urgentWindow or self._window, now, options.Urgent and Awareness.URGENT_LIMIT or Awareness.RATE_LIMIT) then
			why = "rate_limited"
		elseif type(self._d.Notify) ~= "function" then
			why = "no_sink"
		else
			local ok = pcall(self._d.Notify, clip(title), clip(body), level, options.Seconds or 6)
			why = ok and "shown" or "error"
			if ok then
				self._lastShown[id] = now
			end
		end
	end
	local entry = { Time = now, Category = category, Key = tostring(key), Title = clip(title), Body = clip(body), Level = level, Shown = why == "shown", Why = why, Suppressed = 0 }
	self._index[id] = entry
	self._log[#self._log + 1] = entry
	if #self._log > Awareness.LOG_SIZE then
		local removed = table.remove(self._log, 1)
		if self._index[removed.Category .. ":" .. removed.Key] == removed then
			self._index[removed.Category .. ":" .. removed.Key] = nil
		end
	end
	return why
end

-- Newest first, as copies.
function Awareness:Recent()
	local out = {}
	for index = #self._log, 1, -1 do
		local entry = self._log[index]
		out[#out + 1] = { Time = entry.Time, Category = entry.Category, Key = entry.Key, Title = entry.Title, Body = entry.Body, Level = entry.Level, Shown = entry.Shown, Why = entry.Why, Suppressed = entry.Suppressed }
	end
	return out
end

function Awareness:Clear()
	self._log, self._index = {}, {}
end

return Awareness
