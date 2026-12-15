-- Script Center redesign: runtime checks for the data layer (Store) and the thumbnail pipeline (Thumbnails).
-- Run in Roblox Studio with the project mapped as ModuleScripts (same convention as the other *.spec.luau files).
-- Uses in-memory fakes for file access, HTTP and assets, so it checks LOGIC (folders, persistence, migration, cache
-- limits, real-deletion accounting, host allow-list). It does NOT prove Delta behavior; see the device checklist.
local Store = require(script.Parent.Parent.UI.ScriptCenter.Store)
local Thumbnails = require(script.Parent.Parent.UI.ScriptCenter.Thumbnails)
local HttpService = game:GetService("HttpService")

local passed = 0
local function expect(condition, label)
	assert(condition, label)
	passed += 1
end

local PNG = "\137PNG\r\n\26\n" .. string.rep("x", 24)

local function newDisk()
	return { files = {} }
end

local function fsCap(disk, flags)
	flags = flags or {}
	local cap = {}
	function cap:IsAvailable()
		return true
	end
	function cap:Has(key)
		if key == "delfile" then
			return flags.delete ~= false
		elseif key == "listfiles" then
			return flags.list ~= false
		end
		return true
	end
	function cap:Invoke(op, a, b)
		if op == "Exists" then
			return true, disk.files[a] ~= nil
		elseif op == "Read" then
			if disk.files[a] == nil then
				return false, "missing"
			end
			return true, disk.files[a]
		elseif op == "Write" then
			disk.files[a] = b
			return true
		elseif op == "EnsureFolder" then
			return true
		elseif op == "Delete" then
			if flags.delete == false then
				return false, "delfile unavailable"
			end
			if flags.stuck then
				return true -- claims success but the file stays: must NOT be counted as evicted
			end
			disk.files[a] = nil
			return true
		elseif op == "List" then
			local out = {}
			for path in pairs(disk.files) do
				if string.sub(path, 1, #a + 1) == a .. "/" then
					out[#out + 1] = path
				end
			end
			return true, out
		end
		return false, "unknown op"
	end
	return cap
end

local function makeJk(disk, flags, extra)
	local caps = {
		Filesystem = fsCap(disk, flags),
		HTTP = {
			IsAvailable = function()
				return true
			end,
			Has = function(_, key)
				return key == "request"
			end,
			Invoke = function(_, op, request)
				if op == "Request" then
					return true, { StatusCode = 200, Body = PNG, Headers = { ["Content-Type"] = "image/png" } }
				end
				return true, "{}"
			end,
		},
		CustomAssets = {
			IsAvailable = function()
				return true
			end,
			Has = function()
				return true
			end,
			Invoke = function(_, op, path)
				return true, "rbxasset://" .. tostring(path)
			end,
		},
	}
	if extra and extra.NoFs then
		caps.Filesystem = nil
	end
	local state = {}
	return {
		Capabilities = {
			Get = function(_, name)
				return caps[name]
			end,
		},
		Services = {
			Get = function(_, name)
				return name == "HttpService" and HttpService or nil
			end,
		},
		State = {
			Get = function(_, path)
				return state[path]
			end,
			Set = function(_, path, value)
				state[path] = value
			end,
		},
		Config = { Persistence = { Folder = "JkrouztTest" } },
	}
end

local Data = {
	Library = {
		{ Id = "admin", Name = "Admin", Description = "a" },
		{ Id = "gui", Name = "GUI", Description = "g" },
	},
	Thumbnails = {
		CacheFolder = "JkrouztTestCache",
		ScriptBloxHosts = { "scriptblox.com" },
		RobloxHosts = { "roblox.com", "rbxcdn.com" },
		MaxImageBytes = 4096,
		MaxFiles = 3,
		MaxBytes = 1000000,
		MaxConcurrent = 2,
		TimeoutSeconds = 5,
		FailureRetrySeconds = 60,
		UseRobloxGameIconFallback = false,
	},
}

-- ===== Store: folders
local disk = newDisk()
local jk = makeJk(disk)
local store = Store.new(jk, Data)
expect(#store:Folders(false) == 2, "fresh library seeds the configured folders")
expect(store:Folders(true)[3].Id == "uncategorized", "Uncategorized is available as the save target")
local okCreate, folder = store:CreateFolder("  Main   Scripts ")
expect(okCreate and folder.Name == "Main Scripts", "folder names are trimmed and normalized")
expect(select(1, store:CreateFolder("main scripts")) == false, "duplicate folder names are refused case-insensitively")
expect(select(1, store:CreateFolder("Uncategorized")) == false, "reserved name is refused")
expect(select(1, store:CreateFolder("")) == false, "empty folder name is refused")

-- ===== Store: scripts
local okAdd, entry = store:AddEntry({ Title = "Aim", Source = "print(1)", Provider = "ScriptBlox", ProviderId = "abc", Creator = "x", Game = "y" }, folder.Id)
expect(okAdd and entry.Category == "Main Scripts", "saved script lands in the chosen folder")
expect(select(1, store:AddEntry({ Title = "Aim", Source = "print(1)", Provider = "ScriptBlox", ProviderId = "abc" }, folder.Id)) == false, "same provider listing is not saved twice")
expect(select(1, store:AddEntry({ Title = "NoSource", Source = "" }, folder.Id)) == false, "an entry without source is refused")
expect(store:FolderById(folder.Id).Count == 1 and #store:EntriesIn(folder.Id) == 1, "folder count equals folder contents")
expect(store:IsSaved("ScriptBlox", "abc"), "saved state is queryable for the Save button")

-- rename carries scripts along; delete never deletes scripts
expect(select(1, store:RenameFolder(folder.Id, "Daily")) == true and store:GetEntry(entry.Id).Category == "Daily", "rename updates saved scripts")
local okDelete, moved = store:DeleteFolder(folder.Id)
expect(okDelete and moved == 1 and store:GetEntry(entry.Id).Category == "Uncategorized", "deleting a folder moves its scripts to Uncategorized")
expect(select(1, store:DeleteFolder("uncategorized")) == false, "Uncategorized cannot be deleted")

-- ===== Store: persistence round trip and migration
store:CreateFolder("Testing")
expect(store:Flush() == true, "flush writes and verifies the library file")
expect(disk.files["JkrouztTest/ScriptCenter/library.json"] ~= nil, "library.json exists")
local reopened = Store.new(makeJk(disk), Data)
expect(#reopened:Folders(false) == #store:Folders(false) and reopened:TotalScripts() == 1, "a new runtime loads the same folders and scripts")
expect(reopened.loadedFrom == "file", "load reports the file source")

-- a corrupt main file falls back to the backup written by the previous flush
store:CreateFolder("Another")
store:Flush()
disk.files["JkrouztTest/ScriptCenter/library.json"] = "{ not json"
local recovered = Store.new(makeJk(disk), Data)
expect(recovered.loadedFrom == "backup" and recovered:TotalScripts() == 1, "corrupt library falls back to the backup")

-- legacy in-memory entries from the previous Script Center are imported, and unknown categories become folders
local legacyJk = makeJk(newDisk())
legacyJk.State:Set("scriptCenter.saved", { { Id = "old1", Title = "Old", Source = "x", Category = "Hub", Provider = "ScriptBlox", ProviderId = "p1" }, "garbage" })
local migrated = Store.new(legacyJk, Data)
expect(migrated:TotalScripts() == 1, "legacy entries are imported and malformed rows dropped")
local hasHub = false
for _, f in ipairs(migrated:Folders(false)) do
	hasHub = hasHub or f.Name == "Hub"
end
expect(hasHub, "a legacy category without a folder becomes a folder instead of being lost")

-- no file access: works for the session and says so
local sessionOnly = Store.new(makeJk(newDisk(), nil, { NoFs = true }), Data)
expect(select(1, sessionOnly:StatusText()) == "Session only", "without file access the library reports session-only storage")
expect(select(1, sessionOnly:CreateFolder("Temp")) == true, "the library still works for the session")

-- ===== Thumbnails: pure helpers
expect(Thumbnails.Normalize("/images/a.png").Url == "https://scriptblox.com/images/a.png", "root-relative URL resolves against ScriptBlox")
expect(Thumbnails.Normalize("//cdn.scriptblox.com/a.png").Ok, "protocol-relative URL is accepted when https")
expect(not Thumbnails.Normalize("http://scriptblox.com/a.png").Ok, "http is refused")
expect(not Thumbnails.Normalize("https://127.0.0.1/a.png").Ok, "IP literal is refused")
expect(not Thumbnails.Normalize("javascript:alert(1)").Ok, "other schemes are refused")
expect(Thumbnails.ImageKind(PNG) == "png" and Thumbnails.ImageKind("\255\216\255x") == "jpeg", "PNG and JPEG are recognized by signature")
expect(Thumbnails.ImageKind("RIFF1234WEBP") == "webp" and Thumbnails.ImageKind("<html>") == nil, "WebP and HTML are not treated as displayable images")
expect(Thumbnails.HostAllowed("cdn.scriptblox.com", { "scriptblox.com" }) and not Thumbnails.HostAllowed("evilscriptblox.com", { "scriptblox.com" }), "host allow-list matches exact names and real subdomains only")

-- ===== Thumbnails: pipeline
local function wait(condition)
	local started = os.clock()
	while not condition() and os.clock() - started < 4 do
		task.wait(0.05)
	end
end
local function cacheFiles(d)
	local n = 0
	for path in pairs(d.files) do
		if string.find(path, "JkrouztTestCache/t_", 1, true) then
			n += 1
		end
	end
	return n
end
local function resolveMany(thumbs, count)
	local done, results = 0, {}
	for i = 1, count do
		thumbs:Resolve("https://scriptblox.com/images/" .. i .. ".png", function(uri, reason)
			results[i] = { uri = uri, reason = reason }
			done += 1
		end)
	end
	wait(function()
		return done == count
	end)
	return results
end

local d1 = newDisk()
local t1 = Thumbnails.new(makeJk(d1), Data)
expect(t1:IsReady(), "pipeline initializes with all capabilities")
local blocked
t1:Resolve("https://evil.example/x.png", function(uri, reason)
	blocked = reason
end)
wait(function()
	return blocked ~= nil
end)
expect(blocked ~= nil and string.find(blocked, "not allowed", 1, true), "a host outside the allow-list is refused and never fetched")
local r1 = resolveMany(t1, 5)
expect(r1[1].uri ~= nil and r1[5].uri ~= nil, "downloads succeed")
expect(cacheFiles(d1) <= 3 and t1.fileCount <= 3, "cache never holds more than MaxFiles")
expect(t1.stats.evicted == 2 and cacheFiles(d1) == 3, "eviction really deleted files (5 stored, 3 kept)")

-- a deletion that does not actually remove the file is not counted, and the cache stops growing
local d2 = newDisk()
local t2 = Thumbnails.new(makeJk(d2, { stuck = true }), Data)
local r2 = resolveMany(t2, 5)
expect(t2.stats.evicted == 0, "no eviction is claimed when deleting did not work")
expect(r2[4].uri == nil and t2.canDelete == false, "cache stops accepting new images when deletion is ineffective")
expect(cacheFiles(d2) == 3, "the files on disk never exceed the limit")

-- no delete capability: stop at the limit
local d3 = newDisk()
local t3 = Thumbnails.new(makeJk(d3, { delete = false }), Data)
local r3 = resolveMany(t3, 5)
expect(r3[4].uri == nil and string.find(r3[4].reason, "cannot delete", 1, true) ~= nil, "without delfile the cache reports it is full")

-- capability fallback: no file access means placeholders only, not an error
local t4 = Thumbnails.new(makeJk(newDisk(), nil, { NoFs = true }), Data)
expect(not t4:IsReady() and t4:Reason() == "no file access", "missing file access disables thumbnails gracefully")

-- same URL is not downloaded twice
local d5 = newDisk()
local t5 = Thumbnails.new(makeJk(d5), Data)
resolveMany(t5, 1)
local before = t5.stats.downloaded
resolveMany(t5, 1)
expect(t5.stats.downloaded == before and t5.stats.hits >= 1, "an already cached image is reused, not downloaded again")

-- Persistent manifest: cache files must be adopted on restart even when listfiles is unavailable.
local d6 = newDisk()
local t6 = Thumbnails.new(makeJk(d6), Data)
local r6 = resolveMany(t6, 1)
expect(r6[1].uri ~= nil and d6.files["JkrouztTestCache/index.json"] ~= nil, "successful download writes a persistent cache index")
local t6Restart = Thumbnails.new(makeJk(d6, { list = false }), Data)
expect(t6Restart:IsReady() and t6Restart.fileCount == 1, "cache index restores entries without listfiles")
local r6Again = resolveMany(t6Restart, 1)
expect(r6Again[1].uri ~= nil and t6Restart.stats.downloaded == 0 and t6Restart.stats.hits == 1, "restart reuses the cached file without downloading it again")

print(string.format("script_center_redesign_runtime.spec: %d checks passed", passed))
