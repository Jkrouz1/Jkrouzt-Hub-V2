-- Core/Persistence: saves/restores the `settings` branch of State to a JSON file in the executor workspace.
-- Only primitive leaves are persisted; loaded values are type-sanitized, so a hand-edited or stale file
-- can never put a table/function where a number was expected. Enabled/disabled flags are NOT persisted:
-- a re-execution always starts features from their DefaultState.
local Persistence = {}

local ROOT = "settings"
local MAX_DEPTH, MAX_STRING = 7, 200

local function sanitize(value, depth)
	local kind = type(value)
	if kind == "number" then
		return (value == value and value > -1e9 and value < 1e9) and value or nil
	elseif kind == "boolean" then
		return value
	elseif kind == "string" then
		return #value <= MAX_STRING and value or nil
	elseif kind == "table" and depth < MAX_DEPTH then
		local out, any = {}, false
		for key, inner in pairs(value) do
			if type(key) == "string" and key:match("^[%w_]+$") then
				local clean = sanitize(inner, depth + 1)
				if clean ~= nil then
					out[key], any = clean, true
				end
			end
		end
		return any and out or nil
	end
	return nil
end

local function flatten(tbl, prefix, out)
	for key, value in pairs(tbl) do
		local path = prefix .. "." .. key
		if type(value) == "table" then
			flatten(value, path, out)
		else
			out[#out + 1] = { path, value }
		end
	end
	return out
end

-- Save status is published in runtime state (never persisted) at runtime.persistence so the UI and Awareness can show it:
--   State      "unavailable" | "ok" | "pending" | "saving" | "failed"
--   Dirty      true while there are changes that are not yet safely on disk
--   Load       "none" (first run) | "loaded" | "recovered" (from the backup) | "defaults" (file unreadable, no backup) | "unavailable"
--   LoadDetail human-readable explanation of the load result (false when none)
--   LastSavedAt (seconds) / LastError (string or false) / Saves / Failures / Verified (last write was read back and matched)
-- Only data that has actually been written is "saved": while State is "pending", "saving" or "failed" the latest changes exist
-- only in memory, and a failure is retried with backoff but is never guaranteed to succeed.
local STATUS_PATH = "runtime.persistence"
local MAX_WAIT = 10        -- seconds: a continuous stream of edits (slider drag) still gets saved
local BACKUP_EVERY = 30    -- seconds between refreshes of the .bak copy
Persistence.STATUS_PATH = STATUS_PATH

local function publish(jk, patch)
	local current = jk.State:Get(STATUS_PATH)
	local merged = {}
	if type(current) == "table" then
		for key, value in pairs(current) do merged[key] = value end
	end
	for key, value in pairs(patch) do merged[key] = value end
	jk.State:Set(STATUS_PATH, merged)
end

function Persistence.Status(jk)
	local status = jk.State:Get(STATUS_PATH)
	local copy = { State = "unavailable", Dirty = false, Load = "none", LoadDetail = false, LastError = false, Saves = 0, Failures = 0 }
	if type(status) == "table" then
		for key, value in pairs(status) do copy[key] = value end
	end
	return copy
end

-- deps (optional, for tests): { Delay = task.delay-compatible, Now = os.time-compatible }
-- Returns a detach function (flushes pending changes once, then disconnects). Never throws.
function Persistence.attach(jk, log, deps)
	deps = deps or {}
	local delay = deps.Delay or task.delay
	local now = deps.Now or os.time
	local noop = function() end
	local cfg = jk.Config.Persistence or {}
	local fs = jk.Capabilities:Get("Filesystem")
	local http = jk.Services:Get("HttpService")
	if not fs:IsAvailable() or not http then
		log:Info("Persistence", "settings will not be saved (Filesystem/HttpService unavailable)")
		publish(jk, { State = "unavailable", Load = "unavailable", LoadDetail = "Settings are kept for this session only: the executor provides no file access or JSON service.", Dirty = false })
		return noop
	end
	local folder = cfg.Folder or "Jkrouzt"
	local path = folder .. "/" .. (cfg.File or "settings.json")
	local backupPath, corruptPath = path .. ".bak", path .. ".corrupt"
	fs:Invoke("EnsureFolder", folder) -- optional natives; failure is fine

	-- returns data, nil, raw | nil, "missing" | nil, reason, raw
	local function readJson(file)
		local okExists, exists = fs:Invoke("Exists", file)
		if not (okExists and exists) then
			return nil, "missing"
		end
		local okRead, raw = fs:Invoke("Read", file)
		if not okRead or type(raw) ~= "string" then
			return nil, "could not be read: " .. tostring(raw)
		end
		local okDecode, data = pcall(function()
			return http:JSONDecode(raw)
		end)
		if not okDecode or type(data) ~= "table" then
			return nil, "is not valid JSON", raw
		end
		return data, nil, raw
	end
	local function apply(data)
		local clean = sanitize(data[ROOT], 0)
		if type(clean) == "table" then
			for _, entry in ipairs(flatten(clean, ROOT, {})) do
				jk.State:Set(entry[1], entry[2])
			end
		end
	end

	-- ---- load
	local lastGood = nil
	local data, why, raw = readJson(path)
	if data then
		apply(data)
		lastGood = raw
		publish(jk, { Load = "loaded", LoadDetail = false })
		log:Info("Persistence", "restored settings from %s", path)
	elseif why == "missing" then
		publish(jk, { Load = "none", LoadDetail = false })
	else
		if type(raw) == "string" then
			fs:Invoke("Write", corruptPath, raw) -- keep the unreadable file instead of discarding it
		end
		local backup, _, backupRaw = readJson(backupPath)
		if backup then
			apply(backup)
			lastGood = backupRaw
			publish(jk, { Load = "recovered", LoadDetail = "The settings file " .. tostring(why) .. ". Your previous saved settings were restored from the backup copy; the unreadable file was kept as " .. corruptPath .. "." })
			log:Warn("Persistence", "settings file %s; restored from backup", tostring(why))
		else
			publish(jk, { Load = "defaults", LoadDetail = "The settings file " .. tostring(why) .. " and no backup copy exists, so defaults are in use. The unreadable file was kept as " .. corruptPath .. "." })
			log:Warn("Persistence", "settings file %s; using defaults", tostring(why))
		end
	end
	publish(jk, { State = "ok", Dirty = false, LastError = false, Saves = 0, Failures = 0 })

	-- ---- save
	local dirty, generation, token, failures, firstPending, lastBackupAt, attached = false, 0, 0, 0, nil, 0, true
	local save
	local function fail(message)
		failures = failures + 1
		log:Warn("Persistence", "%s (attempt %d)", message, failures)
		publish(jk, { State = "failed", Dirty = true, LastError = message, Failures = failures })
		if attached then
			local mine = token
			delay(math.min(30, 2 ^ failures), function()
				if attached and mine == token and dirty then
					save()
				end
			end)
		end
		return false
	end
	save = function()
		if not dirty then
			return true
		end
		local startedAt = generation
		publish(jk, { State = "saving" })
		local clean = sanitize(jk.State:Get(ROOT) or {}, 0) or {}
		local okEncode, json = pcall(function()
			return http:JSONEncode({ _v = 1, [ROOT] = clean })
		end)
		if not okEncode or type(json) ~= "string" then
			return fail("could not encode settings: " .. tostring(json))
		end
		if lastGood and lastGood ~= json and now() - lastBackupAt >= BACKUP_EVERY then
			fs:Invoke("Write", backupPath, lastGood) -- previous known-good copy; best effort
			lastBackupAt = now()
		end
		local okWrite, err = fs:Invoke("Write", path, json)
		if not okWrite then
			return fail("could not write settings: " .. tostring(err))
		end
		local okRead, back = fs:Invoke("Read", path)
		if okRead and back ~= json then
			return fail("the settings file was written but reading it back did not match, so the save could not be verified")
		end
		lastGood = json
		failures = 0
		if generation == startedAt then
			dirty, firstPending = false, nil
		end
		local previous = Persistence.Status(jk)
		publish(jk, { State = dirty and "pending" or "ok", Dirty = dirty, LastSavedAt = now(), LastError = false, Failures = 0, Saves = (previous.Saves or 0) + 1, Verified = okRead == true })
		return true
	end

	local disconnect = jk.State:Subscribe(ROOT, function()
		dirty = true
		generation = generation + 1
		token = token + 1
		firstPending = firstPending or now()
		local status = Persistence.Status(jk)
		if status.State ~= "pending" or not status.Dirty then
			publish(jk, { State = "pending", Dirty = true })
		end
		local mine = token
		if now() - firstPending >= MAX_WAIT then
			save()
		else
			delay(1, function() -- debounce bursts (slider drags)
				if attached and mine == token then
					save()
				end
			end)
		end
	end)

	return function()
		disconnect()
		token = token + 1
		pcall(save)
		attached = false
	end
end

return Persistence
