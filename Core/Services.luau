-- Core/Services: cached Roblox service resolution. Services.Players, Services:Get("Players").
local Services = {}
Services.__index = Services

function Services.new(capabilities, log)
	local self = setmetatable({ _cache = {}, _capabilities = capabilities, _log = log }, nil)
	-- Method lookup first, then lazy service resolution for capitalized names.
	return setmetatable(self, {
		__index = function(t, key)
			local method = Services[key]
			if method ~= nil then
				return method
			end
			if type(key) == "string" and key:match("^%u") then
				return Services.Get(t, key)
			end
			return nil
		end,
	})
end

-- Returns the service or nil (logged once per name); never throws.
function Services:Get(name)
	local cache = rawget(self, "_cache")
	local cached = cache[name]
	if cached ~= nil then
		return cached or nil
	end
	local ok, service = pcall(function()
		return game:GetService(name)
	end)
	if not ok or service == nil then
		rawget(self, "_log"):Warn("Services", "service '%s' unavailable", tostring(name))
		cache[name] = false
		return nil
	end
	local okClone, cloned = rawget(self, "_capabilities"):Get("Environment"):Invoke("CloneRef", service)
	if okClone and cloned then
		service = cloned
	end
	cache[name] = service
	return service
end

-- Resolves LocalPlayer, waiting up to `timeout` seconds (default 10).
function Services:GetLocalPlayer(timeout)
	local players = self:Get("Players")
	if not players then
		return nil
	end
	local deadline = os.clock() + (timeout or 10)
	while not players.LocalPlayer and os.clock() < deadline do
		task.wait()
	end
	return players.LocalPlayer
end

return Services
