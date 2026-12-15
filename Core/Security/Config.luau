-- Core/Security/Config: the security settings schema, validation and recovery, stored in the existing `settings` State branch
-- (saved by the existing Core/Persistence; there is no separate config system). Pure logic over a State-like object (:Get/:Set).
--
--   settings.security.mode                 "full" | "warn" | "off"                                   default "full"
--   settings.security.blockHighRisk        bool  Full only: block, not just warn, on high-severity findings   default false
--   settings.security.nested               bool  review nested loadstring calls where the executor allows it   default true
--   settings.security.reducedNotice        bool  remind at startup when protection is reduced                  default true
--   settings.security.trustedHosts.<id>    { Host, Sub }        settings.security.blockedHosts.<id>   { Host, Sub }
--   settings.security.trustedHashes.<id>   { Hash, Note }       settings.security.blockedHashes.<id>  { Hash, Note }
--   settings.security.pluginPermissions.<name>   {Name,Hash,Decision=allow|deny} (exact plugin source version only)
--   settings.security.history.{enabled,max,days,storeHost}      (entries live under history.entries; see History)
--   settings.security.telemetry.{enabled,url,includeHost}       OFF by default, a separate opt-in (see Telemetry)
-- Reading never throws and never trusts stored values: anything invalid is replaced by the SAFE default (Full Protection,
-- telemetry off) and listed in cfg.Problems so the UI can say so. Resetting appearance (Core/ThemeStore) never touches this branch.
local ctx = ...
local Url = ctx.Require("Core/Security/Url")
local Hash = ctx.Require("Core/Security/Hash")

local Config = {}

local BASE = "settings.security"
Config.Base = BASE
Config.Modes = { "full", "warn", "off" }
local MODE_SET = { full = true, warn = true, off = true }
Config.Defaults = {
	Mode = "full", BlockHighRisk = false, Nested = true, ReducedNotice = true,
	History = { Enabled = true, Max = 100, Days = 30, StoreHost = true },
	Telemetry = { Enabled = false, IncludeHost = false },
}
Config.MAX_RULES = 100
Config.MAX_HISTORY = 500
Config.MAX_DAYS = 365
Config.Lists = { trustedHosts = "host", blockedHosts = "host", trustedHashes = "hash", blockedHashes = "hash" }
local FLAGS = { blockHighRisk = "BlockHighRisk", nested = "Nested", reducedNotice = "ReducedNotice" }

local function path(...)
	return BASE .. "." .. table.concat({ ... }, ".")
end

local function validId(id)
	return type(id) == "string" and #id >= 2 and #id <= 24 and id:match("^[%w_]+$") ~= nil
end

local function cleanNote(value)
	if type(value) ~= "string" then
		return ""
	end
	return (value:gsub("[%c]", " "):gsub("%s+", " "):sub(1, 40))
end

local function readBool(state, key, default, problems)
	local value = state:Get(path(key))
	if value == nil then
		return default
	end
	if type(value) == "boolean" then
		return value
	end
	problems[#problems + 1] = key .. " was not true/false; using the default"
	return default
end

local function readInt(state, key, default, low, high, problems)
	local value = state:Get(path(key))
	if value == nil then
		return default
	end
	if type(value) == "number" and value == value and value >= low and value <= high and value == math.floor(value) then
		return value
	end
	problems[#problems + 1] = key .. " was out of range; using the default"
	return default
end

local function readList(state, name, problems)
	local kind = Config.Lists[name]
	local raw = state:Get(path(name))
	if raw == nil then
		return {}
	end
	if type(raw) ~= "table" then
		problems[#problems + 1] = name .. " was not a list; ignored"
		return {}
	end
	local out, seen, dropped = {}, {}, 0
	for id, record in pairs(raw) do
		local rule
		if validId(id) and type(record) == "table" then
			if kind == "host" and type(record.Host) == "string" then
				local normalized = Url.NormalizeRuleHost((record.Sub == true and "*." or "") .. record.Host)
				if normalized then
					rule = { Id = id, Host = normalized.Host, Sub = normalized.Sub }
					rule.Key = rule.Host .. (rule.Sub and "*" or "")
				end
			elseif kind == "hash" and Hash.IsHex64(record.Hash) then
				rule = { Id = id, Hash = record.Hash:lower(), Note = cleanNote(record.Note) }
				rule.Key = rule.Hash
			end
		end
		if rule and not seen[rule.Key] and #out < Config.MAX_RULES then
			seen[rule.Key] = true
			out[#out + 1] = rule
		else
			dropped = dropped + 1
		end
	end
	if dropped > 0 then
		problems[#problems + 1] = name .. ": ignored " .. dropped .. " invalid, duplicate or surplus entr" .. (dropped == 1 and "y" or "ies")
	end
	table.sort(out, function(a, b)
		return (a.Host or a.Hash) .. a.Id < (b.Host or b.Hash) .. b.Id
	end)
	return out
end

-- Returns the validated configuration. Always complete; never throws.
function Config.Read(state)
	local problems = {}
	local mode = state:Get(path("mode"))
	if mode == nil then
		mode = Config.Defaults.Mode
	elseif not MODE_SET[mode] then
		problems[#problems + 1] = "mode was not recognised; using Full Protection"
		mode = Config.Defaults.Mode
	end
	local url = state:Get(path("telemetry", "url"))
	if type(url) ~= "string" then
		url = ""
	end
	local urlValid = url ~= "" and Url.ParseWebhook(url) ~= nil
	local telemetryEnabled = readBool(state, "telemetry.enabled", false, problems)
	if telemetryEnabled and not urlValid then
		problems[#problems + 1] = "telemetry is on but the webhook URL is missing or invalid; telemetry is off"
		telemetryEnabled = false
	end
	return {
		Mode = mode,
		BlockHighRisk = readBool(state, "blockHighRisk", Config.Defaults.BlockHighRisk, problems),
		Nested = readBool(state, "nested", Config.Defaults.Nested, problems),
		ReducedNotice = readBool(state, "reducedNotice", Config.Defaults.ReducedNotice, problems),
		TrustedHosts = readList(state, "trustedHosts", problems),
		BlockedHosts = readList(state, "blockedHosts", problems),
		TrustedHashes = readList(state, "trustedHashes", problems),
		BlockedHashes = readList(state, "blockedHashes", problems),
		History = {
			Enabled = readBool(state, "history.enabled", Config.Defaults.History.Enabled, problems),
			Max = readInt(state, "history.max", Config.Defaults.History.Max, 0, Config.MAX_HISTORY, problems),
			Days = readInt(state, "history.days", Config.Defaults.History.Days, 0, Config.MAX_DAYS, problems),
			StoreHost = readBool(state, "history.storeHost", Config.Defaults.History.StoreHost, problems),
		},
		Telemetry = {
			Enabled = telemetryEnabled,
			Url = url,
			UrlValid = urlValid,
			IncludeHost = readBool(state, "telemetry.includeHost", false, problems),
		},
		Problems = problems,
	}
end

-- ------------------------------------------------------------ writers (all validate; none throw)
function Config.SetMode(state, mode)
	if not MODE_SET[mode] then
		return false, "Unknown security mode."
	end
	state:Set(path("mode"), mode)
	return true
end

function Config.SetFlag(state, name, value)
	if not FLAGS[name] or type(value) ~= "boolean" then
		return false, "Unknown or invalid setting."
	end
	state:Set(path(name), value)
	return true
end

function Config.SetHistory(state, field, value)
	if field == "enabled" or field == "storeHost" then
		if type(value) ~= "boolean" then
			return false, "Expected on or off."
		end
	elseif field == "max" then
		if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > Config.MAX_HISTORY then
			return false, "History size must be 0 to " .. Config.MAX_HISTORY .. "."
		end
	elseif field == "days" then
		if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > Config.MAX_DAYS then
			return false, "Retention must be 0 to " .. Config.MAX_DAYS .. " days (0 keeps entries until the size limit)."
		end
	else
		return false, "Unknown history setting."
	end
	state:Set(path("history", field), value)
	return true
end

local function validPluginName(name)
	return type(name) == "string" and #name >= 1 and #name <= 24 and name:match("^[%w_%-]+$") ~= nil
end

-- Per-plugin decisions bind to the exact source fingerprint. A changed plugin file no longer matches and returns to review.
function Config.PluginPermissions(state)
	local stored = state:Get(path("pluginPermissions"))
	local result = {}
	if type(stored) == "table" then
		for key, record in pairs(stored) do
			if validPluginName(key) and type(record) == "table" and validPluginName(record.Name)
				and record.Name:lower() == key:lower() and Hash.IsHex64(record.Hash)
				and (record.Decision == "allow" or record.Decision == "deny") then
				result[#result + 1] = { Name = record.Name, Hash = record.Hash:lower(), Decision = record.Decision }
			end
		end
	end
	table.sort(result, function(a, b) return a.Name:lower() < b.Name:lower() end)
	return result
end

function Config.GetPluginPermission(state, name, hash)
	if not validPluginName(name) or not Hash.IsHex64(hash) then return nil end
	local record = state:Get(path("pluginPermissions", name:lower()))
	if type(record) == "table" and type(record.Name) == "string" and record.Name:lower() == name:lower()
		and type(record.Hash) == "string" and record.Hash:lower() == hash:lower()
		and (record.Decision == "allow" or record.Decision == "deny") then
		return record.Decision
	end
	return nil
end

function Config.SetPluginPermission(state, name, hash, decision)
	if not validPluginName(name) or not Hash.IsHex64(hash) or (decision ~= "allow" and decision ~= "deny") then
		return false, "A valid plugin name, SHA-256 hash, and allow/deny decision are required."
	end
	state:Set(path("pluginPermissions", name:lower()), { Name = name, Hash = hash:lower(), Decision = decision })
	return true
end

function Config.RemovePluginPermission(state, name)
	if not validPluginName(name) then return false, "Invalid plugin name." end
	state:Set(path("pluginPermissions", name:lower()), nil)
	return true
end

-- Telemetry is opt-in and cannot be enabled without a valid webhook URL.
function Config.SetTelemetry(state, field, value)
	if field == "url" then
		if value == nil or value == "" then
			state:Set(path("telemetry", "url"), nil)
			state:Set(path("telemetry", "enabled"), false)
			return true
		end
		if not Url.ParseWebhook(value) then
			return false, "That is not a Discord webhook URL (https://discord.com/api/webhooks/<id>/<token>)."
		end
		state:Set(path("telemetry", "url"), value)
		return true
	elseif field == "enabled" then
		if type(value) ~= "boolean" then
			return false, "Expected on or off."
		end
		if value and not (type(state:Get(path("telemetry", "url"))) == "string" and Url.ParseWebhook(state:Get(path("telemetry", "url")))) then
			return false, "Enter a valid Discord webhook URL before turning telemetry on."
		end
		state:Set(path("telemetry", "enabled"), value)
		return true
	elseif field == "includeHost" then
		if type(value) ~= "boolean" then
			return false, "Expected on or off."
		end
		state:Set(path("telemetry", "includeHost"), value)
		return true
	end
	return false, "Unknown telemetry setting."
end

-- Test seam: replace to make ids deterministic.
Config.GenerateId = function()
	return string.format("r%x%03x", os.time(), math.random(0, 4095))
end

local function newId(state, list)
	for _ = 1, 50 do
		local id = Config.GenerateId()
		if validId(id) and state:Get(path(list, id)) == nil then
			return id
		end
	end
	return nil
end

-- list: trustedHosts | blockedHosts | trustedHashes | blockedHashes. value: host rule text or a SHA-256 hex digest.
-- Returns (true, id, note?) or (false, message). The optional note warns about a rule that will be overridden.
function Config.AddRule(state, list, value, note)
	local kind = Config.Lists[list]
	if not kind then
		return false, "Unknown rule list."
	end
	local cfg = Config.Read(state)
	local current = ({ trustedHosts = cfg.TrustedHosts, blockedHosts = cfg.BlockedHosts, trustedHashes = cfg.TrustedHashes, blockedHashes = cfg.BlockedHashes })[list]
	if #current >= Config.MAX_RULES then
		return false, "This list is full (" .. Config.MAX_RULES .. " entries). Remove one first."
	end
	local record, key
	if kind == "host" then
		local rule, reason = Url.NormalizeRuleHost(value)
		if not rule then
			return false, reason
		end
		record, key = { Host = rule.Host, Sub = rule.Sub }, rule.Host .. (rule.Sub and "*" or "")
	else
		if not Hash.IsHex64(value) then
			return false, "A SHA-256 hash is 64 hexadecimal characters."
		end
		record, key = { Hash = value:lower(), Note = cleanNote(note) }, value:lower()
	end
	for _, existing in ipairs(current) do
		if existing.Key == key then
			return false, "That entry is already in the list."
		end
	end
	local id = newId(state, list)
	if not id then
		return false, "Could not allocate an id. Try again."
	end
	state:Set(path(list, id), record)
	local extra
	if list == "trustedHosts" or list == "trustedHashes" then
		local blockedList = list == "trustedHosts" and cfg.BlockedHosts or cfg.BlockedHashes
		for _, blocked in ipairs(blockedList) do
			if (kind == "host" and Url.HostMatches(record.Host, blocked.Host, blocked.Sub)) or (kind == "hash" and blocked.Hash == record.Hash) then
				extra = "A block rule also matches this entry; block rules always win."
			end
		end
	end
	return true, id, extra
end

function Config.RemoveRule(state, list, id)
	if not Config.Lists[list] or not validId(id) or state:Get(path(list, id)) == nil then
		return false, "That entry no longer exists."
	end
	state:Set(path(list, id), nil)
	return true
end

return Config
