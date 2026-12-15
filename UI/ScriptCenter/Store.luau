-- UI/ScriptCenter/Store: the one folder collection and saved-script list behind every Script Library view.
-- Grid, Switcher, List, folder contents and entry details all read from this object; there is no per-mode copy.
--
-- Persistence: JSON in <Persistence.Folder>/ScriptCenter/library.json (default Jkrouzt/ScriptCenter/library.json), written
-- with a .bak copy and verified by reading it back. Without file access the Library works for the current session only and
-- says so (Store:StatusText). The previous Script Center kept saved scripts in jk.State only (memory); those entries are
-- imported once on load, and jk.State "scriptCenter.saved" is still mirrored for compatibility.
local Store = {}
Store.__index = Store

local VERSION = 1
local MAX_NAME = 28
local SYSTEM_ID = "uncategorized"
local SYSTEM_NAME = "Uncategorized"

local function trim(s)
	s = tostring(s == nil and "" or s)
	s = s:gsub("^%s+", "")
	s = s:gsub("%s+$", "")
	return s
end

local function cleanName(s)
	s = trim(s)
	s = s:gsub("%c", "")
	s = s:gsub("%s+", " ")
	return s
end

local function nameKey(s)
	return string.lower(cleanName(s))
end

local function copyTable(t)
	local out = {}
	for key, value in pairs(t) do
		out[key] = value
	end
	return out
end

local function normalizeEntry(raw, serial)
	if type(raw) ~= "table" then
		return nil
	end
	local e = copyTable(raw)
	local function str(key, fallback)
		if type(e[key]) ~= "string" then
			e[key] = fallback
		end
	end
	str("Id", "legacy_" .. tostring(serial))
	str("Title", "Untitled script")
	str("Source", "")
	str("Provider", "Local")
	str("Creator", "Unknown creator")
	str("Game", "Unknown game")
	str("Category", SYSTEM_NAME)
	if type(e.ProviderId) ~= "string" then
		e.ProviderId = tostring(e.ProviderId or "")
	end
	if type(e.Slug) ~= "string" then
		e.Slug = tostring(e.Slug or "")
	end
	if trim(e.Title) == "" then
		e.Title = "Untitled script"
	end
	if cleanName(e.Category) == "" then
		e.Category = SYSTEM_NAME
	end
	return e
end

local function sameScript(a, b)
	if a.Id == b.Id then
		return true
	end
	return a.Provider == b.Provider and a.ProviderId ~= "" and a.ProviderId == b.ProviderId
end

function Store.new(jk, Data)
	local self = setmetatable({
		jk = jk,
		Data = Data or {},
		folders = {},
		saved = {},
		dirty = false,
		pending = false,
		persist = "session", -- "saved" | "session" | "failed"
		persistDetail = "",
		loadedFrom = "none",
		seededDefaults = {},
		counter = 0,
		rev = 0,
	}, Store)
	self:_load()
	return self
end

function Store:_io()
	local jk = self.jk
	local fs = jk and jk.Capabilities and jk.Capabilities:Get("Filesystem")
	local http = jk and jk.Services and jk.Services:Get("HttpService")
	if fs and fs:IsAvailable() and http then
		return fs, http
	end
	return nil
end

function Store:_paths()
	local cfg = (self.jk and self.jk.Config and self.jk.Config.Persistence) or {}
	local base = cfg.Folder or "Jkrouzt"
	local dir = base .. "/ScriptCenter"
	return base, dir, dir .. "/library.json"
end

local function readJson(fs, http, path)
	local okE, exists = fs:Invoke("Exists", path)
	if not (okE and exists) then
		return nil, "missing"
	end
	local okR, raw = fs:Invoke("Read", path)
	if not okR or type(raw) ~= "string" or raw == "" then
		return nil, "unreadable"
	end
	local okD, data = pcall(function()
		return http:JSONDecode(raw)
	end)
	if not okD or type(data) ~= "table" then
		return nil, "corrupt", raw
	end
	return data
end

function Store:_newId()
	self.counter = self.counter + 1
	local id
	repeat
		id = "f" .. tostring(os.time()) .. "_" .. tostring(self.counter)
		self.counter = self.counter + 1
		local clash = false
		for _, folder in ipairs(self.folders) do
			if folder.Id == id then
				clash = true
			end
		end
	until not clash
	return id
end

function Store:_seedFolders()
	local list = {}
	for _, folder in ipairs(self.Data.Library or {}) do
		list[#list + 1] = { Id = tostring(folder.Id), Name = cleanName(folder.Name), Description = tostring(folder.Description or ""), CreatedAt = 0 }
	end
	return list
end

function Store:_normalizeFolders(rawFolders)
	local out, ids, names = {}, {}, {}
	if type(rawFolders) == "table" then
		for _, raw in ipairs(rawFolders) do
			if type(raw) == "table" and type(raw.Name) == "string" then
				local name = cleanName(raw.Name)
				local key = nameKey(name)
				local id = type(raw.Id) == "string" and raw.Id or ""
				if name ~= "" and key ~= SYSTEM_ID and not names[key] and id ~= "" and id ~= SYSTEM_ID and not ids[id] then
					ids[id], names[key] = true, true
					out[#out + 1] = { Id = id, Name = name, Description = type(raw.Description) == "string" and raw.Description or "", CreatedAt = tonumber(raw.CreatedAt) or 0 }
				end
			end
		end
	end
	return out
end

function Store:_load()
	local jk = self.jk
	local legacy = jk and jk.State and jk.State:Get("scriptCenter.saved")
	local fs, http = self:_io()
	local data
	if fs then
		local base, dir, path = self:_paths()
		fs:Invoke("EnsureFolder", base)
		fs:Invoke("EnsureFolder", dir)
		local why, raw
		data, why, raw = readJson(fs, http, path)
		if data then
			self.loadedFrom = "file"
		else
			if why == "corrupt" and raw then
				fs:Invoke("Write", path .. ".corrupt", raw)
			end
			local backup = readJson(fs, http, path .. ".bak")
			if backup then
				data = backup
				self.loadedFrom = "backup"
				self.dirty = true
			end
		end
		self.persist = "saved"
	else
		self.persist = "session"
		self.persistDetail = "This executor provides no file access, so saved scripts last for this session only."
	end

	local changed = false
	if data and type(data.seededDefaults) == "table" then
		for seedId, wasSeeded in pairs(data.seededDefaults) do
			if wasSeeded == true then self.seededDefaults[tostring(seedId)] = true end
		end
	end
	local folders = data and self:_normalizeFolders(data.folders) or nil
	if not folders or (#folders == 0 and not (data and type(data.folders) == "table")) then
		folders = self:_seedFolders()
	end
	self.folders = folders

	local saved = {}
	if data and type(data.saved) == "table" then
		for _, raw in ipairs(data.saved) do
			local entry = normalizeEntry(raw, #saved + 1)
			if entry then
				saved[#saved + 1] = entry
			end
		end
	end
	if type(legacy) == "table" then
		for _, raw in ipairs(legacy) do
			local entry = normalizeEntry(raw, #saved + 1)
			if entry then
				local duplicate = false
				for _, existing in ipairs(saved) do
					if sameScript(existing, entry) then
						duplicate = true
					end
				end
				if not duplicate then
					saved[#saved + 1] = entry
					changed = true
				end
			end
		end
	end
	self.saved = saved

	-- Refresh metadata for known curated defaults on existing installations. Preserve user-edited
	-- title, folder and source; only migrate the one known Star Glitcher source that this catalog supersedes.
	local defaultsById = {}
	for _, defaultEntry in ipairs(self.Data.LibraryDefaults or {}) do
		defaultsById[tostring(defaultEntry.SeedId or defaultEntry.Id or "")] = defaultEntry
	end
	for _, existing in ipairs(self.saved) do
		local seedId = tostring(existing.SeedId or existing.Id or "")
		local defaultEntry = defaultsById[seedId]
		if defaultEntry then
			for _, key in ipairs({ "Provider", "OriginLabel", "Creator", "CreatorProfile", "OriginalConcept", "ModifiedBy", "SourceReference", "Trust", "ThumbnailPath" }) do
				local value = defaultEntry[key]
				if existing[key] ~= value then
					existing[key] = value
					changed = true
				end
			end
			if seedId == "dhika_star_glitcher" and tostring(existing.Source):find("BloxinStud10/24%-Hours") then
				existing.Source = defaultEntry.Source
				changed = true
			end
		end
	end

	-- Seed owner-curated defaults once. The marker survives deletion, so removed defaults stay removed.
	for _, defaultEntry in ipairs(self.Data.LibraryDefaults or {}) do
		local seedId = tostring(defaultEntry.SeedId or defaultEntry.Id or "")
		if seedId ~= "" and not self.seededDefaults[seedId] then
			local entry = normalizeEntry(defaultEntry, #self.saved + 1)
			entry.SeedId = seedId
			local duplicate = false
			for _, existing in ipairs(self.saved) do
				if existing.SeedId == seedId or existing.Id == entry.Id then duplicate = true break end
			end
			if not duplicate then self.saved[#self.saved + 1] = entry end
			self.seededDefaults[seedId] = true
			changed = true
		end
	end

	-- Every saved script must belong to a real folder: unknown categories become folders instead of being dropped.
	for _, entry in ipairs(self.saved) do
		local key = nameKey(entry.Category)
		if key ~= SYSTEM_ID then
			local found
			for _, folder in ipairs(self.folders) do
				if nameKey(folder.Name) == key then
					found = folder
				end
			end
			if not found then
				found = { Id = self:_newId(), Name = cleanName(entry.Category), Description = "", CreatedAt = os.time() }
				self.folders[#self.folders + 1] = found
				changed = true
			end
			if entry.Category ~= found.Name then
				entry.Category = found.Name
				changed = true
			end
		elseif entry.Category ~= SYSTEM_NAME then
			entry.Category = SYSTEM_NAME
			changed = true
		end
	end
	if changed or self.dirty then
		self:_commit()
	else
		self:_mirror()
	end
	pcall(function()
		if jk and jk.Runtime and jk.Runtime.OnShutdown then
			jk.Runtime:OnShutdown(function()
				self:Flush()
			end)
		end
	end)
end

function Store:_mirror()
	local jk = self.jk
	if jk and jk.State then
		pcall(function()
			jk.State:Set("scriptCenter.saved", self.saved)
		end)
	end
end

function Store:_commit()
	self.rev = self.rev + 1
	self:_mirror()
	self.dirty = true
	if self.pending then
		return
	end
	self.pending = true
	task.delay(0.8, function()
		self.pending = false
		self:Flush()
	end)
end

function Store:Flush()
	if not self.dirty then
		return true
	end
	local fs, http = self:_io()
	if not fs then
		self.persist = "session"
		return false
	end
	local base, dir, path = self:_paths()
	fs:Invoke("EnsureFolder", base)
	fs:Invoke("EnsureFolder", dir)
	local function fail(message)
		self.persist = "failed"
		self.persistDetail = message
		if not self.retrying then
			self.retrying = true
			task.delay(6, function()
				self.retrying = false
				if self.dirty then
					self:Flush()
				end
			end)
		end
		return false
	end
	local okEnc, json = pcall(function()
		return http:JSONEncode({ _v = VERSION, folders = self.folders, saved = self.saved, seededDefaults = self.seededDefaults })
	end)
	if not okEnc or type(json) ~= "string" then
		return fail("Could not encode the library: " .. tostring(json))
	end
	local okE, exists = fs:Invoke("Exists", path)
	if okE and exists then
		local okR, previous = fs:Invoke("Read", path)
		if okR and type(previous) == "string" and previous ~= "" then
			fs:Invoke("Write", path .. ".bak", previous)
		end
	end
	local okW, err = fs:Invoke("Write", path, json)
	if not okW then
		return fail("Could not write the library file: " .. tostring(err))
	end
	local okB, back = fs:Invoke("Read", path)
	if not okB or back ~= json then
		return fail("The library file was written but reading it back did not match.")
	end
	self.dirty = false
	self.persist = "saved"
	self.persistDetail = ""
	self.savedAt = os.time()
	return true
end

-- Short honest status for the Library header.
function Store:StatusText()
	if self.persist == "session" then
		return "Session only", "No file access: saved scripts are lost when the hub is re-executed."
	elseif self.persist == "failed" then
		return "Save failed", self.persistDetail
	elseif self.dirty then
		return "Saving…", ""
	end
	return "Saved to disk", ""
end

----------------------------------------------------------------------------- queries
function Store:_count(name)
	local key = nameKey(name)
	local n = 0
	for _, entry in ipairs(self.saved) do
		if nameKey(entry.Category) == key then
			n = n + 1
		end
	end
	return n
end

-- Ordered folder list used by every Library presentation mode.
-- Uncategorized is listed last, and only when it holds scripts (or includeEmptySystem is true).
function Store:Folders(includeEmptySystem)
	local out = {}
	for _, folder in ipairs(self.folders) do
		out[#out + 1] = { Id = folder.Id, Name = folder.Name, Description = folder.Description, System = false, Count = self:_count(folder.Name) }
	end
	local loose = self:_count(SYSTEM_NAME)
	if loose > 0 or includeEmptySystem then
		out[#out + 1] = { Id = SYSTEM_ID, Name = SYSTEM_NAME, Description = "Scripts without a selected folder.", System = true, Count = loose }
	end
	return out
end

function Store:FolderById(id)
	if id == SYSTEM_ID then
		return { Id = SYSTEM_ID, Name = SYSTEM_NAME, Description = "Scripts without a selected folder.", System = true, Count = self:_count(SYSTEM_NAME) }
	end
	for _, folder in ipairs(self.folders) do
		if folder.Id == id then
			return { Id = folder.Id, Name = folder.Name, Description = folder.Description, System = false, Count = self:_count(folder.Name) }
		end
	end
	return nil
end

function Store:EntriesIn(folderId)
	local folder = self:FolderById(folderId)
	local out = {}
	if not folder then
		return out
	end
	local key = nameKey(folder.Name)
	for _, entry in ipairs(self.saved) do
		if nameKey(entry.Category) == key then
			out[#out + 1] = entry
		end
	end
	return out
end

function Store:TotalScripts()
	return #self.saved
end

function Store:GetEntry(id)
	for _, entry in ipairs(self.saved) do
		if entry.Id == id then
			return entry
		end
	end
	return nil
end

function Store:FolderOfEntry(entry)
	if not entry then
		return nil
	end
	local key = nameKey(entry.Category)
	if key == SYSTEM_ID then
		return self:FolderById(SYSTEM_ID)
	end
	for _, folder in ipairs(self.folders) do
		if nameKey(folder.Name) == key then
			return self:FolderById(folder.Id)
		end
	end
	return self:FolderById(SYSTEM_ID)
end

function Store:IsSaved(provider, providerId)
	if type(providerId) ~= "string" or providerId == "" then
		return false
	end
	for _, entry in ipairs(self.saved) do
		if entry.Provider == provider and entry.ProviderId == providerId then
			return true
		end
	end
	return false
end

----------------------------------------------------------------------------- folder mutations
function Store:_validateName(name, exceptId)
	local clean = cleanName(name)
	if clean == "" then
		return nil, "Enter a folder name."
	end
	if #clean > MAX_NAME then
		return nil, "Folder names can be up to " .. MAX_NAME .. " characters."
	end
	local key = nameKey(clean)
	if key == SYSTEM_ID then
		return nil, "That name is reserved."
	end
	for _, folder in ipairs(self.folders) do
		if folder.Id ~= exceptId and nameKey(folder.Name) == key then
			return nil, "A folder with that name already exists."
		end
	end
	return clean
end

function Store:CreateFolder(name)
	local clean, why = self:_validateName(name, nil)
	if not clean then
		return false, why
	end
	local folder = { Id = self:_newId(), Name = clean, Description = "", CreatedAt = os.time() }
	self.folders[#self.folders + 1] = folder
	self:_commit()
	return true, folder
end

function Store:RenameFolder(id, name)
	if id == SYSTEM_ID then
		return false, "Uncategorized cannot be renamed."
	end
	local clean, why = self:_validateName(name, id)
	if not clean then
		return false, why
	end
	for _, folder in ipairs(self.folders) do
		if folder.Id == id then
			local old = folder.Name
			folder.Name = clean
			for _, entry in ipairs(self.saved) do
				if nameKey(entry.Category) == nameKey(old) then
					entry.Category = clean
				end
			end
			self:_commit()
			return true, folder
		end
	end
	return false, "Folder not found."
end

-- Deleting a folder never deletes scripts: they move to Uncategorized. Returns ok, movedCount.
function Store:DeleteFolder(id)
	if id == SYSTEM_ID then
		return false, "Uncategorized cannot be deleted."
	end
	for index, folder in ipairs(self.folders) do
		if folder.Id == id then
			local moved = 0
			for _, entry in ipairs(self.saved) do
				if nameKey(entry.Category) == nameKey(folder.Name) then
					entry.Category = SYSTEM_NAME
					moved = moved + 1
				end
			end
			table.remove(self.folders, index)
			self:_commit()
			return true, moved
		end
	end
	return false, "Folder not found."
end

----------------------------------------------------------------------------- script mutations
-- entry: { Title, Source, Provider, ProviderId, Slug, Creator, Game, Key, Verified, Patched, ... }
function Store:AddEntry(entry, folderId)
	if type(entry) ~= "table" or type(entry.Source) ~= "string" or entry.Source == "" then
		return false, "This listing did not include source code, so there is nothing to save."
	end
	local folder = self:FolderById(folderId or SYSTEM_ID) or self:FolderById(SYSTEM_ID)
	local clean = normalizeEntry(entry, #self.saved + 1)
	clean.Provider = tostring(entry.Provider or "Local")
	if clean.ProviderId ~= "" and self:IsSaved(clean.Provider, clean.ProviderId) then
		return false, "This listing is already in your Library."
	end
	clean.SavedAt = os.time()
	clean.Category = folder.Name
	clean.Id = tostring(entry.Id or clean.Slug or clean.Title) .. "_" .. tostring(clean.SavedAt) .. "_" .. tostring(#self.saved + 1)
	self.saved[#self.saved + 1] = clean
	self:_commit()
	return true, clean, folder
end

function Store:UpdateEntry(id, title, folderId)
	local entry = self:GetEntry(id)
	if not entry then
		return false, "Saved entry not found."
	end
	local newTitle = cleanName(title)
	if newTitle == "" then
		return false, "A title cannot be empty."
	end
	local folder = self:FolderById(folderId or SYSTEM_ID) or self:FolderById(SYSTEM_ID)
	entry.Title = newTitle
	entry.Category = folder.Name
	self:_commit()
	return true, entry
end

function Store:RemoveEntry(id)
	for index, entry in ipairs(self.saved) do
		if entry.Id == id then
			table.remove(self.saved, index)
			self:_commit()
			return true
		end
	end
	return false
end

Store.SystemId = SYSTEM_ID
Store.SystemName = SYSTEM_NAME
Store.MaxName = MAX_NAME
return Store
