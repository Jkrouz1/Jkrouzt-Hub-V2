-- Core/Capabilities: the ONLY place that touches executor-specific globals.
-- Every capability is probed at runtime (type check); nothing is assumed to exist.
-- NOTE: capabilities are detected by probing, not verified against Delta documentation
-- (no Delta docs were supplied). Each Probe lists exactly which native names it looks for.
local Capability = {}
Capability.__index = Capability

-- Looks up a global function in the executor environment without ever throwing.
local function find(name)
	local ok, value = pcall(function()
		if type(getgenv) == "function" then
			local env = getgenv()
			if type(env) == "table" and env[name] ~= nil then
				return env[name]
			end
		end
		return getfenv(1)[name]
	end)
	if ok and type(value) == "function" then
		return value
	end
	return nil
end

local function robloxService(name)
	local ok, service = pcall(function()
		return game:GetService(name)
	end)
	return ok and service or nil
end

function Capability.new(name, spec, log)
	local self = setmetatable({
		Name = name,
		Description = spec.Description or "",
		Ops = spec.Ops or {},
		Natives = spec.Natives or {}, -- native names looked for (documentation of the probe)
		_impl = nil,
	}, Capability)
	local ok, impl = pcall(spec.Probe, find)
	if ok then
		if type(impl) == "table" then
			self._impl = impl
		end
	elseif log then
		log:Warn("Capabilities", "probe for %s failed: %s", name, tostring(impl))
	end
	return self
end

function Capability:IsAvailable()
	return self._impl ~= nil
end

-- True when an optional native (by probe key) was found, e.g. Filesystem:Has("makefolder").
function Capability:Has(key)
	return self._impl ~= nil and self._impl[key] ~= nil
end

-- Normalized operation call. Returns (ok, result...) and never throws.
function Capability:Invoke(op, ...)
	if not self._impl then
		return false, self.Name .. " capability is unavailable"
	end
	local fn = self.Ops[op]
	if not fn then
		return false, self.Name .. " has no operation '" .. tostring(op) .. "'"
	end
	return pcall(fn, self._impl, ...)
end

--------------------------------------------------------------------------------
-- Adapter specs
--------------------------------------------------------------------------------
local SPECS = {}

SPECS.Environment = {
	Description = "Shared executor environment and service reference cloning",
	Natives = { "getgenv", "cloneref (optional)" },
	Probe = function(f)
		local getgenv = f("getgenv")
		if not getgenv then
			return nil
		end
		return { getgenv = getgenv, cloneref = f("cloneref") }
	end,
	Ops = {
		Shared = function(i)
			return i.getgenv()
		end,
		CloneRef = function(i, instance)
			if i.cloneref then
				return i.cloneref(instance)
			end
			return instance
		end,
	},
}

SPECS.Execution = {
	Description = "Compile and run source strings",
	Natives = { "loadstring" },
	Probe = function(f)
		local loadstring = f("loadstring")
		return loadstring and { loadstring = loadstring } or nil
	end,
	Ops = {
		Load = function(i, source, chunkName)
			local fn, err = i.loadstring(source, chunkName)
			if not fn then
				error(err or "compile failed", 0)
			end
			return fn
		end,
	},
}

SPECS.HTTP = {
	Description = "HTTP GET / request",
	Natives = { "request | http_request", "game:HttpGet" },
	Probe = function(f)
		local request = f("request") or f("http_request")
		if not request then
			local okSyn, synEnv = pcall(function()
				if type(getgenv) == "function" then return getgenv().syn end
				return getfenv(1).syn
			end)
			if okSyn and type(synEnv) == "table" and type(synEnv.request) == "function" then request = synEnv.request end
		end
		local okGet, httpGet = pcall(function()
			return game.HttpGet
		end)
		if not request and not (okGet and type(httpGet) == "function") then
			return nil
		end
		return { request = request, httpget = (okGet and type(httpGet) == "function") and httpGet or nil }
	end,
	Ops = {
		Get = function(i, url)
			if i.httpget then
				return game:HttpGet(url)
			end
			local response = i.request({ Url = url, Method = "GET" })
			if type(response) ~= "table" or response.Body == nil then
				error("request returned no body", 0)
			end
			return response.Body
		end,
		Request = function(i, options)
			if not i.request then
				error("no request function available", 0)
			end
			return i.request(options)
		end,
	},
}

SPECS.Filesystem = {
	Description = "Workspace file access",
	Natives = { "readfile", "writefile", "isfile", "isfolder (optional)", "makefolder (optional)", "delfile (optional)", "listfiles (optional)", "getcustomasset (optional)", "getcustomasset (optional alias: getsynasset)" },
	Probe = function(f)
		local readfile, writefile, isfile = f("readfile"), f("writefile"), f("isfile")
		if not (readfile and writefile and isfile) then
			return nil
		end
		return {
			readfile = readfile,
			writefile = writefile,
			isfile = isfile,
			isfolder = f("isfolder"),
			makefolder = f("makefolder"),
			delfile = f("delfile"),
			listfiles = f("listfiles"),
			getcustomasset = f("getcustomasset") or f("getsynasset"),
		}
	end,
	Ops = {
		Read = function(i, path)
			return i.readfile(path)
		end,
		Write = function(i, path, contents)
			i.writefile(path, contents)
			return true
		end,
		Exists = function(i, path)
			return i.isfile(path) == true
		end,
		EnsureFolder = function(i, path)
			if type(path) ~= "string" or path == "" then
				error("invalid folder path", 0)
			end
			if i.isfolder then
				if i.isfolder(path) then
					return true
				end
				if not i.makefolder then
					error("makefolder unavailable", 0)
				end
				i.makefolder(path)
				if not i.isfolder(path) then
					error("folder creation could not be verified", 0)
				end
				return true
			end
			if not i.makefolder then
				error("isfolder and makefolder are unavailable", 0)
			end
			-- Some executors expose makefolder without isfolder. Create normally; if it already exists,
			-- verify access with a tiny write/read probe rather than treating every makefolder error as success.
			local okMake = pcall(i.makefolder, path)
			if okMake then
				return true
			end
			local probe = path .. "/.__jkrouzt_folder_probe"
			local okWrite = pcall(i.writefile, probe, "Jkrouzt folder access")
			if not okWrite then
				error("folder could not be created or verified without isfolder", 0)
			end
			local okRead, contents = pcall(i.readfile, probe)
			if i.delfile then
				pcall(i.delfile, probe)
			end
			if not okRead or contents ~= "Jkrouzt folder access" then
				error("existing folder failed its write/read probe", 0)
			end
			return true
		end,
		-- Optional natives. Callers must treat a missing function as "cannot delete/list", never as success.
		Delete = function(i, path)
			if not i.delfile then
				error("delfile unavailable", 0)
			end
			i.delfile(path)
			return true
		end,
		List = function(i, path)
			if not i.listfiles then
				error("listfiles unavailable", 0)
			end
			return i.listfiles(path)
		end,
		Asset = function(i, path)
			if not i.getcustomasset then
				error("getcustomasset/getsynasset unavailable", 0)
			end
			return i.getcustomasset(path)
		end,
	},
}

SPECS.CustomAssets = {
	Description = "Resolve executor-local image and texture files through getcustomasset/getsynasset",
	Natives = { "getcustomasset | getsynasset", "isfile (optional)" },
	Probe = function(f)
		local getAsset = f("getcustomasset") or f("getsynasset")
		if not getAsset then return nil end
		return { getAsset = getAsset, isfile = f("isfile") }
	end,
	Ops = {
		Resolve = function(i, path)
			if type(path) ~= "string" or path == "" then error("invalid asset path", 0) end
			if i.isfile then
				local exists = i.isfile(path)
				if exists == false then error("asset file not found: " .. path, 0) end
			end
			local uri = i.getAsset(path)
			if type(uri) ~= "string" or uri == "" then error("custom asset API returned no URI", 0) end
			return uri
		end,
	},
}

SPECS.Clipboard = {
	Description = "Copy text to clipboard",
	Natives = { "setclipboard | toclipboard" },
	Probe = function(f)
		local set = f("setclipboard") or f("toclipboard")
		return set and { set = set } or nil
	end,
	Ops = {
		Set = function(i, text)
			i.set(tostring(text))
			return true
		end,
	},
}

SPECS.Rendering = {
	Description = "Where GUIs can be parented",
	Natives = { "gethui (optional)", "CoreGui", "PlayerGui" },
	Probe = function(f)
		if not robloxService("Players") then
			return nil
		end
		return { gethui = f("gethui") }
	end,
	Ops = {
		GetGuiParent = function(i)
			if i.gethui then
				local ok, hidden = pcall(i.gethui)
				if ok and typeof(hidden) == "Instance" then
					return hidden
				end
			end
			local core = robloxService("CoreGui")
			if core then
				local probe = Instance.new("Folder")
				local ok = pcall(function()
					probe.Parent = core
				end)
				local usable = ok and probe.Parent == core
				probe:Destroy()
				if usable then
					return core
				end
			end
			local player = robloxService("Players").LocalPlayer
			local playerGui = player and player:WaitForChild("PlayerGui", 5)
			if not playerGui then
				error("no GUI parent available", 0)
			end
			return playerGui
		end,
	},
}

SPECS.Input = {
	Description = "Input device information (Roblox-native; no executor input APIs assumed)",
	Natives = { "UserInputService" },
	Probe = function()
		return robloxService("UserInputService") and {} or nil
	end,
	Ops = {
		IsTouch = function()
			return game:GetService("UserInputService").TouchEnabled
		end,
		HasKeyboard = function()
			return game:GetService("UserInputService").KeyboardEnabled
		end,
	},
}

SPECS.Introspection = {
	Description = "Optional client-side garbage-collector table inspection for supported game-specific weapon adapters",
	Natives = { "getgc" },
	Probe = function(f)
		local getgc = f("getgc")
		return getgc and { getgc = getgc } or nil
	end,
	Ops = {
		GetGC = function(i, includeTables)
			return i.getgc(includeTables == true)
		end,
	},
}

SPECS.Performance = {
	Description = "Frame-rate cap control (optional executor function)",
	Natives = { "setfpscap" },
	Probe = function(f)
		local setfpscap = f("setfpscap")
		return setfpscap and { setfpscap = setfpscap } or nil
	end,
	Ops = {
		SetFpsCap = function(i, fps)
			i.setfpscap(fps)
			return true
		end,
	},
}

SPECS.Runtime = {
	Description = "Executor identity and teleport queue (all optional)",
	Natives = { "identifyexecutor (optional)", "queue_on_teleport (optional)" },
	Probe = function(f)
		return { identifyexecutor = f("identifyexecutor"), queue_on_teleport = f("queue_on_teleport") }
	end,
	Ops = {
		ExecutorName = function(i)
			if i.identifyexecutor then
				local name, version = i.identifyexecutor()
				return tostring(name or "Unknown"), version and tostring(version) or nil
			end
			return "Unknown", nil
		end,
	},
}

--------------------------------------------------------------------------------
-- Registry
--------------------------------------------------------------------------------
local Capabilities = {}
Capabilities.__index = Capabilities
Capabilities.Capability = Capability

function Capabilities.new(log)
	local self = setmetatable({ _log = log, _caps = {}, _order = {} }, Capabilities)
	for _, name in ipairs({ "Environment", "Execution", "HTTP", "Filesystem", "CustomAssets", "Clipboard", "Rendering", "Input", "Introspection", "Performance", "Runtime" }) do
		self:Register(name, SPECS[name])
	end
	return self
end

-- Adapter extension point: spec = { Description, Natives, Probe(find) -> impl|nil, Ops = { Name = fn(impl, ...) } }
function Capabilities:Register(name, spec)
	if not self._caps[name] then
		self._order[#self._order + 1] = name
	end
	self._caps[name] = Capability.new(name, spec, self._log)
	return self._caps[name]
end

-- Never returns nil: unknown names yield an unavailable capability.
function Capabilities:Get(name)
	local cap = self._caps[name]
	if not cap then
		cap = Capability.new(name, { Description = "unknown capability", Probe = function() return nil end }, nil)
		self._caps[name] = cap
	end
	return cap
end

function Capabilities:IsAvailable(name)
	return self:Get(name):IsAvailable()
end

-- Returns the names from `required` that are not available.
function Capabilities:Missing(required)
	local missing = {}
	for _, name in ipairs(required or {}) do
		if not self:IsAvailable(name) then
			missing[#missing + 1] = name
		end
	end
	return missing
end

function Capabilities:Report()
	local report = {}
	for _, name in ipairs(self._order) do
		local cap = self._caps[name]
		report[#report + 1] = {
			Name = name,
			Available = cap:IsAvailable(),
			Description = cap.Description,
			Natives = cap.Natives,
		}
	end
	return report
end

-- Cross-script boundary table: getgenv() when present, otherwise _G (documented fallback).
function Capabilities:SharedEnv()
	local ok, env = self:Get("Environment"):Invoke("Shared")
	if ok and type(env) == "table" then
		return env, "getgenv"
	end
	return _G, "_G"
end

return Capabilities
