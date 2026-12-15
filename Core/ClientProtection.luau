-- Core/ClientProtection: on-demand, read-only client diagnostics for the current experience.
-- This module does NOT intercept Player:Kick, RemoteEvents, metamethods, or server enforcement.
-- It only classifies text already present in LogService history and reports directly readable session facts.
-- Keyword matches are weak heuristics, never proof of a kick attempt, anti-cheat action, or ban.
local ClientProtection = {}

ClientProtection.MAX_LOG_ENTRIES = 500

local SIGNALS = {
	{ Id = "kick", Label = "Kick-related wording", Terms = { "kick", "kicked", "kicking" } },
	{ Id = "ban", Label = "Ban-related wording", Terms = { "ban", "banned", "banning" } },
	{ Id = "anticheat", Label = "Anti-cheat wording", Terms = { "anti-cheat", "anticheat", "anti cheat" } },
	{ Id = "enforcement", Label = "Enforcement / violation wording", Terms = { "exploit detected", "unauthorized", "violation detected", "cheat detected" } },
}

local function lower(value)
	return type(value) == "string" and value:lower() or ""
end

-- Pure, bounded analysis. Input entries are { message = string, messageType = string }.
function ClientProtection.AnalyzeLogEntries(entries, limit)
	local result = {
		Available = type(entries) == "table",
		Scanned = 0,
		Warnings = 0,
		Errors = 0,
		Signals = {},
		SignalCount = 0,
	}
	if type(entries) ~= "table" then
		return result
	end
	local counts = {}
	for _, signal in ipairs(SIGNALS) do counts[signal.Id] = 0 end
	local maxEntries = math.min(math.max(math.floor(tonumber(limit) or ClientProtection.MAX_LOG_ENTRIES), 0), ClientProtection.MAX_LOG_ENTRIES)
	local first = math.max(1, #entries - maxEntries + 1)
	for index = first, #entries do
		local entry = entries[index]
		if type(entry) == "table" then
			result.Scanned += 1
			local kindValue = entry.messageType or entry.MessageType or ""
			local kind = tostring(kindValue)
			if kind == "MessageWarning" or kind == "Warning" or kind:match("MessageWarning$") then result.Warnings += 1 end
			if kind == "MessageError" or kind == "Error" or kind:match("MessageError$") then result.Errors += 1 end
			local message = lower(entry.message or entry.Message)
			for _, signal in ipairs(SIGNALS) do
				local matched = false
				for _, term in ipairs(signal.Terms) do
					if string.find(message, term, 1, true) then
						matched = true
						break
					end
				end
				if matched then counts[signal.Id] += 1 end
			end
		end
	end
	for _, signal in ipairs(SIGNALS) do
		local count = counts[signal.Id]
		if count > 0 then
			result.Signals[#result.Signals + 1] = { Id = signal.Id, Label = signal.Label, Count = count }
			result.SignalCount += count
		end
	end
	return result
end

local function safeNumber(value)
	return type(value) == "number" and value > 0 and value == math.floor(value) and value < 9007199254740992
end

-- input: { GameId, PlaceId, Logs, LogAvailable, Modules, SecurityMode }
-- The output is descriptive, not a numeric safety score.
function ClientProtection.Summarize(input)
	input = type(input) == "table" and input or {}
	local logs = input.Logs or ClientProtection.AnalyzeLogEntries(nil)
	local report = {
		GameId = safeNumber(input.GameId) and input.GameId or nil,
		PlaceId = safeNumber(input.PlaceId) and input.PlaceId or nil,
		LogAvailable = input.LogAvailable == true and logs.Available == true,
		LogsScanned = tonumber(logs.Scanned) or 0,
		Warnings = tonumber(logs.Warnings) or 0,
		Errors = tonumber(logs.Errors) or 0,
		Signals = type(logs.Signals) == "table" and logs.Signals or {},
		SignalCount = tonumber(logs.SignalCount) or 0,
		ModulesTotal = tonumber(input.ModulesTotal) or 0,
		ModulesUnavailable = tonumber(input.ModulesUnavailable) or 0,
		SecurityMode = type(input.SecurityMode) == "string" and input.SecurityMode or "unavailable",
	}
	if report.SignalCount > 0 then
		report.Status = "caution"
		report.Headline = "Caution: enforcement-related wording appeared in client logs."
		report.Decision = "Review the messages in context. These matches are keyword heuristics and do not prove a kick attempt, anti-cheat detection, or ban."
	elseif not report.LogAvailable then
		report.Status = "limited_visibility"
		report.Headline = "Limited visibility: client log history could not be read."
		report.Decision = "The check cannot evaluate recent client output. Do not interpret missing data as a clean result."
	elseif report.Warnings > 0 or report.Errors > 0 then
		report.Status = "review_output"
		report.Headline = "Review client output: warnings or errors were found."
		report.Decision = "These may be unrelated game or Hub issues. Review the Console for context before deciding."
	else
		report.Status = "no_matching_signals"
		report.Headline = "No matching enforcement-related wording was found in the scanned logs."
		report.Decision = "This is not a safety clearance. Server enforcement and unlogged client behavior remain unknown."
	end
	return report
end

-- User-initiated snapshot. No background polling, network requests, or state changes.
function ClientProtection.Assess(jk)
	local gameId, placeId
	pcall(function() gameId = game.GameId; placeId = game.PlaceId end)
	local logEntries, logAvailable = nil, false
	local logService
	if jk and jk.Services then
		local serviceOk, service = pcall(function() return jk.Services:Get("LogService") end)
		if serviceOk then logService = service end
	end
	if logService then
		local ok, entries = pcall(function() return logService:GetLogHistory() end)
		if ok and type(entries) == "table" then logEntries, logAvailable = entries, true end
	end
	local logs = ClientProtection.AnalyzeLogEntries(logEntries)
	local total, unavailable = 0, 0
	if jk and jk.Modules and type(jk.Modules.List) == "function" then
		local ok, modules = pcall(function() return jk.Modules:List({ Type = "Feature", IncludeHidden = true }) end)
		if ok and type(modules) == "table" then
			for _, module in ipairs(modules) do
				total += 1
				if module.Availability ~= "Available" then unavailable += 1 end
			end
		end
	end
	local securityMode = "unavailable"
	if jk and jk.Security and type(jk.Security.Config) == "function" then
		local ok, cfg = pcall(function() return jk.Security:Config() end)
		if ok and type(cfg) == "table" then securityMode = tostring(cfg.Mode or "unavailable") end
	end
	return ClientProtection.Summarize({
		GameId = gameId, PlaceId = placeId, Logs = logs, LogAvailable = logAvailable,
		ModulesTotal = total, ModulesUnavailable = unavailable, SecurityMode = securityMode,
	})
end

function ClientProtection.Format(report)
	report = type(report) == "table" and report or {}
	local lines = {
		tostring(report.Headline or "Risk check has not been run."),
		"Universe: " .. tostring(report.GameId or "unavailable") .. "  |  Place: " .. tostring(report.PlaceId or "unavailable"),
		"Client logs scanned: " .. tostring(report.LogsScanned or 0) .. "  |  Warnings: " .. tostring(report.Warnings or 0) .. "  |  Errors: " .. tostring(report.Errors or 0),
		"Hub features: " .. tostring(report.ModulesTotal or 0) .. " total  |  " .. tostring(report.ModulesUnavailable or 0) .. " unavailable",
		"Jkrouzt source-review mode: " .. tostring(report.SecurityMode or "unavailable") .. " (covers source loaded through Jkrouzt's gateway only)",
	}
	for _, signal in ipairs(report.Signals or {}) do
		lines[#lines + 1] = "Signal: " .. tostring(signal.Label) .. " (" .. tostring(signal.Count) .. " matching log entries)"
	end
	lines[#lines + 1] = tostring(report.Decision or "")
	lines[#lines + 1] = "Cannot observe: local Player:Kick calls, remote-to-LocalScript causality, server anti-cheat logic, or server kick/ban decisions."
	lines[#lines + 1] = "No interception, prevention, enforcement bypass, or guarantee is provided. No report data is uploaded."
	return table.concat(lines, "\n")
end

return ClientProtection
