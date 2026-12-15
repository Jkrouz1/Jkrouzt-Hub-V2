-- Core/Security/Url: strict URL parsing and host-rule matching for the security gateway.
-- Pure Lua/Luau common subset (no Roblox APIs); tested under plain Lua 5.3 in the offline development suite
--
-- Why not prefix/substring matching: "https://example.com.evil.com", "https://example.com@evil.com",
-- "https://evilexample.com", "https://example.com:443@evil.com" and "https://EXAMPLE.com./" all contain or start with
-- "example.com". Rules here compare whole DNS labels of a parsed host and reject credentials in URLs.
local Url = {}

local MAX_URL = 2048

-- Returns a table or (nil, reason):
--   { Scheme, Host, Port, Path, Query, IsIp, Punycode, Ambiguous }
-- Host is lower-case without a trailing dot. Path has dot-segments resolved and %2e decoded; Ambiguous is true when the path
-- contains an encoded slash or backslash (allow-style matching must treat such a URL as unmatched).
function Url.Parse(input)
	if type(input) ~= "string" then
		return nil, "URL must be text"
	end
	if input == "" or #input > MAX_URL then
		return nil, "URL is empty or too long"
	end
	if input:find("[%c%s\\]") then
		return nil, "URL contains whitespace, control characters or backslashes"
	end
	if input:find("[\128-\255]") then
		return nil, "URL contains non-ASCII characters (use the punycode form)"
	end
	local scheme, rest = input:match("^(%a[%w+.-]*)://(.*)$")
	if not scheme then
		return nil, "URL must start with a scheme such as https://"
	end
	scheme = scheme:lower()
	if scheme ~= "https" and scheme ~= "http" then
		return nil, "unsupported URL scheme: " .. scheme
	end
	local authority, tail = rest:match("^([^/?#]*)(.*)$")
	if authority == "" then
		return nil, "URL has no host"
	end
	if authority:find("@", 1, true) then
		return nil, "URLs with embedded credentials (user@host) are not accepted"
	end
	local host, port = authority, nil
	if authority:sub(1, 1) == "[" then
		return nil, "IPv6 literal hosts are not accepted"
	end
	local h, p = authority:match("^(.-):(%d*)$")
	if h then
		host = h
		if p == "" then
			return nil, "URL has an empty port"
		end
		port = tonumber(p)
		if not port or port < 1 or port > 65535 then
			return nil, "URL port is out of range"
		end
	end
	host = host:lower():gsub("%.$", "")
	if host == "" or #host > 253 then
		return nil, "URL host is empty or too long"
	end
	local isIp = host:match("^%d+%.%d+%.%d+%.%d+$") ~= nil
	local punycode = false
	if isIp then
		for octet in host:gmatch("%d+") do
			if #octet > 3 or tonumber(octet) > 255 then
				return nil, "invalid IPv4 address"
			end
		end
	else
		if not host:find(".", 1, true) then
			return nil, "URL host must be a fully qualified domain name"
		end
		for label in host:gmatch("[^.]+") do
			if #label > 63 or not (label:match("^[a-z0-9]$") or label:match("^[a-z0-9][a-z0-9-]*[a-z0-9]$")) then
				return nil, "URL host contains an invalid label: " .. label
			end
			if label:sub(1, 4) == "xn--" then
				punycode = true
			end
		end
		if host:find("..", 1, true) then
			return nil, "URL host has an empty label"
		end
	end
	local pathAndQuery = tail:gsub("#.*$", "")
	local rawPath, query = pathAndQuery:match("^([^?]*)%??(.*)$")
	if rawPath == "" then
		rawPath = "/"
	end
	local ambiguous = rawPath:lower():find("%%2f", 1, false) ~= nil or rawPath:lower():find("%%5c", 1, false) ~= nil
	local segments = {}
	for segment in rawPath:gmatch("[^/]+") do
		local decoded = segment:gsub("%%(%x%x)", function(hex)
			local byte = tonumber(hex, 16)
			if byte == 0x2e or byte == 0x2d or byte == 0x5f or (byte >= 0x30 and byte <= 0x39) or (byte >= 0x41 and byte <= 0x5a) or (byte >= 0x61 and byte <= 0x7a) then
				return string.char(byte)
			end
			return nil
		end)
		if decoded == ".." then
			segments[#segments] = nil
		elseif decoded ~= "." then
			segments[#segments + 1] = segment
		end
	end
	return {
		Scheme = scheme,
		Host = host,
		Port = port,
		Path = "/" .. table.concat(segments, "/"),
		Query = query,
		IsIp = isIp,
		Punycode = punycode,
		Ambiguous = ambiguous,
	}
end

-- Whole-label host rule matching. includeSubdomains lets "example.com" also match "a.b.example.com", never "example.com.evil.com".
function Url.HostMatches(host, ruleHost, includeSubdomains)
	if type(host) ~= "string" or type(ruleHost) ~= "string" or host == "" or ruleHost == "" then
		return false
	end
	host, ruleHost = host:lower(), ruleHost:lower()
	if host == ruleHost then
		return true
	end
	if includeSubdomains and not host:match("^%d+%.%d+%.%d+%.%d+$") then
		local suffix = "." .. ruleHost
		return #host > #suffix and host:sub(-#suffix) == suffix
	end
	return false
end

-- Accepts "example.com", "*.example.com", ".example.com" or a full https URL (host is taken, a path is ignored).
-- Returns { Host, Sub } or (nil, reason).
function Url.NormalizeRuleHost(input)
	if type(input) ~= "string" then
		return nil, "rule must be text"
	end
	local text = input:gsub("^%s+", ""):gsub("%s+$", "")
	local sub = false
	if text:sub(1, 2) == "*." then
		sub, text = true, text:sub(3)
	elseif text:sub(1, 1) == "." then
		sub, text = true, text:sub(2)
	end
	if text:find("://", 1, true) then
		local parsed, reason = Url.Parse(text)
		if not parsed then
			return nil, reason
		end
		return { Host = parsed.Host, Sub = sub }
	end
	local parsed, reason = Url.Parse("https://" .. text)
	if not parsed then
		return nil, reason
	end
	if parsed.Path ~= "/" or text:find("/", 1, true) or text:find("?", 1, true) then
		return nil, "enter a host name only (for example example.com or *.example.com)"
	end
	if parsed.Port then
		return nil, "host rules do not take a port"
	end
	if parsed.IsIp and sub then
		return nil, "an IP address cannot include subdomains"
	end
	return { Host = parsed.Host, Sub = sub }
end

-- Exact Discord webhook endpoints only (used for telemetry): https, host is discord.com / discordapp.com (optionally ptb. or
-- canary.), path /api/webhooks/<digits>/<token>, no query. Returns parsed table or (nil, reason).
-- options.AllowQuery permits a plain query such as ?wait=true or ?thread_id=123 (letters, digits, _ - = & only).
function Url.ParseWebhook(input, options)
	local parsed, reason = Url.Parse(input)
	if not parsed then
		return nil, reason
	end
	if parsed.Scheme ~= "https" or parsed.Port then
		return nil, "webhook must be https on the default port"
	end
	local host = parsed.Host
	local ok = host == "discord.com" or host == "discordapp.com" or host == "ptb.discord.com" or host == "canary.discord.com"
	if not ok then
		return nil, "webhook host must be discord.com or discordapp.com"
	end
	local queryOk = parsed.Query == "" or (options and options.AllowQuery == true and parsed.Query:match("^[%w_=&%-]+$") ~= nil)
	if not queryOk or parsed.Ambiguous or not parsed.Path:match("^/api/webhooks/%d+/[%w_%-]+$") then
		return nil, "not a Discord webhook URL"
	end
	return parsed
end

return Url
