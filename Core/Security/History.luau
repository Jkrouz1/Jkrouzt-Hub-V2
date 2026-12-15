-- Core/Security/History: bounded, privacy-minimal record of security decisions, stored in the settings branch (so the existing
-- persistence saves it) under settings.security.history.entries.<id>.
-- Stored per entry: time, kind, outcome, actor, policy action/reason/code, mode, inspection status/level, decision code,
-- SHA-256 of the source and (optionally)
-- the host name. NEVER stored: source code, full URLs/paths/queries, player or game identifiers, webhook URLs.
-- Retention: at most `max` entries and at most `days` days (0 days = size limit only). Users can clear it at any time.
local History = {}

local BASE = "settings.security.history.entries"
local seq = 0

local function token(value, limit)
	if type(value) ~= "string" then
		return nil
	end
	local clean = value:gsub("[^%w%._%-:]", ""):sub(1, limit or 32)
	return clean ~= "" and clean or nil
end

local function hostToken(value)
	if type(value) ~= "string" then
		return nil
	end
	local clean = value:lower():gsub("[^%w%.%-]", ""):sub(1, 100)
	return clean ~= "" and clean or nil
end

-- entry: { Kind, Outcome, Status, Level, Code, Hash, Host }; cfg: Config.Read result. Returns (true, id) or false.
function History.Record(state, cfg, entry, now)
	if not cfg.History.Enabled or cfg.History.Max <= 0 then
		return false
	end
	seq = (seq + 1) % 10000
	local id = string.format("e%010d%04d", now, seq)
	local record = {
		T = now, K = token(entry.Kind), O = token(entry.Outcome), M = token(cfg.Mode), S = token(entry.Status), L = token(entry.Level), C = token(entry.Code, 40),
	}
	-- Additive optional diagnostics keep existing persisted history readable without a migration.
	record.A = token(entry.Actor, 60)
	record.P = token(entry.Action, 16)
	record.R = token(entry.Rule, 40)
	if type(entry.Reason) == "string" then record.Q = entry.Reason:gsub("[%c]", " "):sub(1, 120) end
	if type(entry.Hash) == "string" and entry.Hash:match("^%x+$") and #entry.Hash == 64 then
		record.X = entry.Hash:lower()
	end
	if cfg.History.StoreHost then
		record.H = hostToken(entry.Host)
	end
	state:Set(BASE .. "." .. id, record)
	History.Prune(state, cfg, now)
	return true, id
end

local function sorted(state)
	local entries = state:Get(BASE)
	local list = {}
	if type(entries) == "table" then
		for id, record in pairs(entries) do
			if type(id) == "string" and id:match("^e%d+$") and type(record) == "table" and type(record.T) == "number" then
			list[#list + 1] = { Id = id, Time = record.T, Kind = record.K, Outcome = record.O, Mode = record.M, Status = record.S, Level = record.L, Code = record.C, Hash = record.X, Host = record.H, Actor = record.A, Action = record.P, Rule = record.R, Reason = record.Q }
			end
		end
	end
	table.sort(list, function(a, b) return a.Id > b.Id end) -- newest first (ids start with the zero-padded time)
	return list
end

function History.List(state, limit)
	local list = sorted(state)
	if limit and #list > limit then
		for index = #list, limit + 1, -1 do list[index] = nil end
	end
	return list
end

-- Applies retention; returns how many entries were removed.
function History.Prune(state, cfg, now)
	local list, removed = sorted(state), 0
	local cutoff = cfg.History.Days > 0 and (now - cfg.History.Days * 86400) or nil
	for index = #list, 1, -1 do
		local old = cutoff and list[index].Time < cutoff
		local surplus = (#list - removed) > cfg.History.Max
		if old or surplus then
			state:Set(BASE .. "." .. list[index].Id, nil)
			removed = removed + 1
		end
	end
	return removed
end

function History.Clear(state)
	local count = #sorted(state)
	state:Set(BASE, nil)
	return count
end

function History.Counts(state)
	local counts = { Total = 0 }
	for _, entry in ipairs(sorted(state)) do
		counts.Total = counts.Total + 1
		counts[entry.Outcome or "unknown"] = (counts[entry.Outcome or "unknown"] or 0) + 1
	end
	return counts
end

return History
