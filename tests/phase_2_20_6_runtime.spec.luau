-- Run in Roblox Studio/Luau with the module loaded as Core/ClientProtection.
local ClientProtection = require(script.Parent.Parent.Core.ClientProtection)
local passed = 0
local function expect(condition, label)
	assert(condition, label)
	passed += 1
end

local logs = {
	{ message = "ordinary output", messageType = "MessageOutput" },
	{ message = "The player was kicked by a moderator", messageType = "MessageWarning" },
	{ message = "Anti-cheat notice: unauthorized action", messageType = "MessageError" },
}
local analyzed = ClientProtection.AnalyzeLogEntries(logs)
expect(analyzed.Available == true, "table input is available")
expect(analyzed.Scanned == 3, "all bounded entries scanned")
expect(analyzed.Warnings == 1, "warning count")
expect(analyzed.Errors == 1, "error count")
expect(analyzed.SignalCount >= 3, "kick, anti-cheat and enforcement wording signalled")

local caution = ClientProtection.Summarize({ GameId = 123, PlaceId = 456, Logs = analyzed, LogAvailable = true })
expect(caution.Status == "caution", "keyword signals produce caution, not a verdict")
expect(caution.GameId == 123 and caution.PlaceId == 456, "game identity retained")
expect(caution.Decision:find("do not prove", 1, true) ~= nil, "heuristic limitation disclosed")

local cleanLogs = ClientProtection.AnalyzeLogEntries({ { message = "ordinary output", messageType = "MessageOutput" } })
local clean = ClientProtection.Summarize({ Logs = cleanLogs, LogAvailable = true })
expect(clean.Status == "no_matching_signals", "no matching wording status")
expect(clean.Decision:find("not a safety clearance", 1, true) ~= nil, "no-signal result is not clearance")

local unavailable = ClientProtection.Summarize({ Logs = ClientProtection.AnalyzeLogEntries(nil), LogAvailable = false })
expect(unavailable.Status == "limited_visibility", "unavailable log source is limited visibility")
expect(unavailable.Status ~= "no_matching_signals", "unavailable is never treated as clean")

local formatted = ClientProtection.Format(caution)
expect(formatted:find("local Player:Kick calls", 1, true) ~= nil, "format lists local kick visibility limit")
expect(formatted:find("remote-to-LocalScript causality", 1, true) ~= nil, "format lists remote causality visibility limit")
expect(formatted:find("No report data is uploaded", 1, true) ~= nil, "format states privacy behavior")

print(string.format("Phase 2.20.6 runtime tests: %d passed", passed))
return passed
