-- Core/Security/Telemetry: OPTIONAL, separately opted-in webhook reports about security events.
--   * Off unless the user enables it AND supplies a valid Discord webhook URL (validated by exact host/path, see Url.ParseWebhook).
--   * Sends only what Telemetry.Included lists. Never: source code, full URLs, player/place/server ids, IP, executor, credentials.
--     The host name is included only if the user opts in separately.
--   * Fire-and-forget on a separate task with a rate limit. A failure is recorded and otherwise ignored. A telemetry result is
--     never an input to any security decision: the Gateway decides first and dispatches afterwards.
local ctx = ...
local Url = ctx.Require("Core/Security/Url")

local Telemetry = {}

Telemetry.Included = {
	"Event type and outcome (for example blocked, cancelled)",
	"Protection mode in effect",
	"Highest finding severity and the matching rule ids",
	"SHA-256 fingerprint of the source (not the source)",
	"UTC time and the Jkrouzt version",
}
Telemetry.Excluded = {
	"Source code and script contents",
	"The full address (host name only if you separately opt in)",
	"Roblox user names, user ids, game, place or server ids",
	"Your IP address and executor name",
	"Your webhook URL or any credential",
}
Telemetry.EVENTS = { blocked = true, warned_continue = true, cancelled = true, needs_review = true, fetch_failed = true, changed = true, mode_changed = true }
Telemetry.MIN_INTERVAL = 2
Telemetry.MAX_PER_SESSION = 30

local function clean(value, pattern, limit)
	if type(value) ~= "string" then
		return nil
	end
	return (value:gsub(pattern, ""):sub(1, limit))
end

-- event: { Outcome, Kind?, Level?, Rules = {ids}, Hash?, Host?, Mode?, Time }. Returns the webhook payload table, or nil when the
-- event type is not one that is reported.
function Telemetry.Build(event, cfg, version)
	if type(event) ~= "table" or not Telemetry.EVENTS[event.Outcome] then
		return nil
	end
	local parts = {
		"Jkrouzt Security",
		"event=" .. (clean(event.Outcome, "[^%w_]", 24) or "unknown"),
		"mode=" .. (clean(event.Mode or cfg.Mode, "[^%w_]", 8) or "?"),
	}
	if event.Level then parts[#parts + 1] = "level=" .. clean(event.Level, "[^%w_]", 8) end
	if type(event.Rules) == "table" and #event.Rules > 0 then
		local ids = {}
		for index, id in ipairs(event.Rules) do
			if index <= 12 then ids[#ids + 1] = clean(id, "[^%w_]", 32) end
		end
		parts[#parts + 1] = "rules=" .. table.concat(ids, ",")
	end
	if type(event.Hash) == "string" and #event.Hash == 64 and event.Hash:match("^%x+$") then
		parts[#parts + 1] = "sha256=" .. event.Hash:lower()
	end
	if cfg.Telemetry.IncludeHost and event.Host then
		parts[#parts + 1] = "host=" .. (clean(event.Host, "[^%w%.%-]", 100) or "")
	end
	parts[#parts + 1] = "t=" .. os.date("!%Y-%m-%dT%H:%M:%SZ", event.Time or os.time())
	parts[#parts + 1] = "v=" .. (clean(version, "[^%w%.%-]", 16) or "?")
	return { username = "Jkrouzt Security", content = table.concat(parts, " | ") }
end

-- What the settings screen shows before the user opts in.
function Telemetry.Preview(cfg, version)
	local parsed = cfg.Telemetry.Url ~= "" and Url.ParseWebhook(cfg.Telemetry.Url) or nil
	local sample = Telemetry.Build({ Outcome = "blocked", Level = "high", Rules = { "EXEC_REMOTE_LOAD" }, Hash = string.rep("ab", 32), Host = "example.com", Mode = cfg.Mode, Time = 0 }, cfg, version)
	return {
		Destination = parsed and parsed.Host or nil,
		Included = Telemetry.Included,
		Excluded = Telemetry.Excluded,
		Sample = sample and sample.content or "",
		HostIncluded = cfg.Telemetry.IncludeHost,
	}
end

function Telemetry.NewLimiter()
	return { Last = nil, Count = 0 }
end

-- deps: { Request(options) -> ok, response|err, Encode(table) -> json, Spawn(fn), Now() -> seconds, Limiter, Version, Log, OnResult(status, detail) }
-- Returns immediately: "disabled" | "invalid_url" | "not_reported" | "throttled" | "unavailable" | "queued". Never throws.
function Telemetry.Dispatch(cfg, event, deps)
	local ok, status = pcall(function()
		if not cfg.Telemetry.Enabled then
			return "disabled"
		end
		if not cfg.Telemetry.UrlValid or not Url.ParseWebhook(cfg.Telemetry.Url) then
			return "invalid_url"
		end
		local payload = Telemetry.Build(event, cfg, deps.Version)
		if not payload then
			return "not_reported"
		end
		if type(deps.Request) ~= "function" or type(deps.Encode) ~= "function" or type(deps.Spawn) ~= "function" then
			return "unavailable"
		end
		local now = deps.Now()
		local limiter = deps.Limiter
		if limiter.Count >= Telemetry.MAX_PER_SESSION or (limiter.Last and now - limiter.Last < Telemetry.MIN_INTERVAL) then
			return "throttled"
		end
		limiter.Last, limiter.Count = now, limiter.Count + 1
		local body = deps.Encode(payload)
		local url = cfg.Telemetry.Url
		deps.Spawn(function()
			local sent, result = pcall(deps.Request, { Url = url, Method = "POST", Headers = { ["Content-Type"] = "application/json" }, Body = body })
			local success = sent and result ~= false
			if deps.OnResult then
				pcall(deps.OnResult, success and "sent" or "failed", success and nil or tostring(result))
			end
		end)
		return "queued"
	end)
	if not ok then
		return "unavailable"
	end
	return status
end

return Telemetry
