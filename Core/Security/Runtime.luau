-- Core/Security/Runtime: assembles the real Gateway from the executor capabilities (HTTP, Execution, Environment) and Roblox
-- services. All environment access is isolated here; Core/Security/Gateway itself stays pure and testable.
-- This module and the Gateway's injected Compile adapter are the ONLY places in Jkrouzt that reach the executor's compile
-- primitive (through the `Execution` capability). the runtime keeps the executor compilation adapter centralized.
local ctx = ...
local Gateway = ctx.Require("Core/Security/Gateway")

local Runtime = {}

local function capability(jk, name)
	local ok, cap = pcall(function() return jk.Capabilities:Get(name) end)
	if ok and cap and cap:IsAvailable() then
		return cap
	end
	return nil
end

-- Returns a Gateway. SetConfirm / SetNotice let the UI attach the prompt and the notification sink after the runtime exists.
function Runtime.Create(jk, version)
	local deps
	deps = {
		State = jk.State,
		Log = jk.Log,
		Version = version,
		Now = os.time,
		Fetch = function(url)
			local http = capability(jk, "HTTP")
			if not http then
				return false, "HTTP is unavailable in this executor"
			end
			return http:Invoke("Get", url)
		end,
		Compile = function(source, chunkName)
			local execution = capability(jk, "Execution")
			if not execution then
				return nil, "loadstring is unavailable in this executor"
			end
			local ok, fn = execution:Invoke("Load", source, chunkName)
			if ok then
				return fn
			end
			return nil, fn
		end,
		SetEnv = function(fn, env)
			local ok, setter = pcall(function() return setfenv end)
			if not ok or type(setter) ~= "function" then
				return false
			end
			return pcall(setter, fn, env) -- (ok, ...) : the gateway treats a falsy first result as "not wrapped"
		end,
		GlobalEnv = function()
			local ok, env = pcall(function() return jk.Capabilities:SharedEnv() end)
			if ok and type(env) == "table" then
				return env
			end
			return nil
		end,
		Request = function(options)
			local http = capability(jk, "HTTP")
			if not http then
				error("HTTP is unavailable", 0)
			end
			local ok, response = http:Invoke("Request", options)
			if not ok then
				error(tostring(response), 0)
			end
			if type(response) == "table" and type(response.StatusCode) == "number" and response.StatusCode >= 400 then
				error("HTTP " .. response.StatusCode, 0)
			end
			return true
		end,
		Encode = function(value)
			return game:GetService("HttpService"):JSONEncode(value)
		end,
		Spawn = function(fn)
			task.spawn(fn)
		end,
	}
	local gateway = Gateway.new(deps)
	function gateway:SetConfirm(fn) deps.Confirm = fn end
	function gateway:SetNotice(fn) deps.Notice = fn end
	function gateway:SetTelemetryResult(fn) deps.OnTelemetryResult = fn end
	return gateway
end

return Runtime
