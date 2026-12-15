-- UI/ScriptCenter/Thumbnails: asynchronous, bounded thumbnail pipeline for Script Search.
--
-- Roblox cannot show an arbitrary web image, so a thumbnail is: validated URL -> HTTP download -> PNG/JPEG check ->
-- file in ONE dedicated executor cache folder (outside the Jkrouzt project tree) -> getcustomasset -> ImageLabel.
--
-- Rules this module enforces:
--   * Every capability is used only if it exists. Missing HTTP, file access or custom assets means the card keeps its
--     cyan placeholder; it never breaks the result list.
--   * Hosts are an allow-list (Data.Thumbnails). A URL on any other host is refused and counted, never fetched.
--   * Responses are limited to PNG/JPEG within MaxImageBytes. WebP/GIF cannot be shown by Roblox and are rejected.
--   * The cache is bounded by file count and bytes. Space is freed only by really deleting a file (delfile), and a
--     deletion counts only after the file is confirmed gone. If deleting is unavailable or does not work, the cache stops
--     taking new images at its limit; it never pretends files were evicted.
--   * At most MaxConcurrent downloads run at once; each has a timeout and its own error handling.
--   * Nothing here touches script source or execution.
local Thumbs = {}
Thumbs.__index = Thumbs

local function hostAllowed(host, list)
	for _, allowed in ipairs(list or {}) do
		if host == allowed or host:sub(-(#allowed + 1)) == "." .. allowed then
			return true
		end
	end
	return false
end

-- Two independent 32-bit hashes -> a 64-bit cache key, so two URLs never share a file by accident.
local function hashUrl(s)
	local a, b = 5381, 0
	for i = 1, #s do
		local c = s:byte(i)
		a = (a * 33 + c) % 4294967296
		b = (c + b * 65599) % 4294967296
	end
	return string.format("%08x%08x", a, b)
end

local function imageKind(bytes)
	if type(bytes) ~= "string" then
		return nil
	end
	if #bytes >= 8 and bytes:sub(1, 8) == "\137PNG\r\n\26\n" then
		return "png"
	end
	if #bytes >= 3 and bytes:sub(1, 3) == "\255\216\255" then
		return "jpeg"
	end
	if #bytes >= 12 and bytes:sub(1, 4) == "RIFF" and bytes:sub(9, 12) == "WEBP" then
		return "webp"
	end
	if #bytes >= 3 and bytes:sub(1, 3) == "GIF" then
		return "gif"
	end
	return nil
end

-- Classify a provider-supplied URL. Relative forms resolve against ScriptBlox. Returns { Ok, Url, Host, Form, Reason }.
local function normalizeUrl(raw)
	local result = { Ok = false, Form = "none" }
	if type(raw) ~= "string" then
		result.Reason = "not a string"
		return result
	end
	local u = raw:gsub("^%s+", "")
	u = u:gsub("%s+$", "")
	if u == "" then
		result.Reason = "empty"
		return result
	end
	if u:match("^https?://") then
		result.Form = "absolute"
	elseif u:sub(1, 2) == "//" then
		u = "https:" .. u
		result.Form = "protocol-relative"
	elseif u:sub(1, 1) == "/" then
		u = "https://scriptblox.com" .. u
		result.Form = "root-relative"
	elseif u:match("^%a[%w+.-]*:") then
		result.Form = "other-scheme"
		result.Reason = "unsupported scheme"
		return result
	else
		u = "https://scriptblox.com/" .. u
		result.Form = "bare-relative"
	end
	local scheme, hostport = u:match("^(%a+)://([^/%?#]+)")
	if not scheme then
		result.Reason = "unparseable URL"
		return result
	end
	if hostport:find("@", 1, true) then
		result.Reason = "userinfo in URL"
		return result
	end
	local host = hostport:lower()
	host = host:gsub(":%d+$", "")
	result.Host = host
	if scheme ~= "https" then
		result.Reason = "not https"
		return result
	end
	if host == "localhost" or not host:find("%.") or not host:match("^[%w%.%-]+$") or host:match("^%d+%.%d+%.%d+%.%d+$") then
		result.Reason = "invalid host"
		return result
	end
	result.Ok = true
	result.Url = u
	return result
end

Thumbs.Normalize = normalizeUrl
Thumbs.ImageKind = imageKind
Thumbs.HashUrl = hashUrl
Thumbs.HostAllowed = hostAllowed

function Thumbs.new(jk, Data)
	local cfg = (Data and Data.Thumbnails) or {}
	local self = setmetatable({
		jk = jk,
		cfg = cfg,
		entries = {},
		queue = {},
		active = 0,
		files = {},
		fileCount = 0,
		bytes = 0,
		tick = os.time(),
		indexWriteFailed = false,
		lastFailure = nil,
		iconUrls = {},
		iconWaiters = {},
		blockedHosts = {},
		stats = { shown = 0, failed = 0, blocked = 0, hits = 0, downloaded = 0, evicted = 0, full = 0 },
		ready = false,
		disabledReason = nil,
		canDelete = false,
		canList = false,
		hasRequest = false,
	}, Thumbs)
	self:_init()
	return self
end

function Thumbs:_init()
	local jk = self.jk
	local caps = jk and jk.Capabilities
	if not caps then
		self.disabledReason = "capabilities unavailable"
		return
	end
	self.http = caps:Get("HTTP")
	self.fs = caps:Get("Filesystem")
	self.assets = caps:Get("CustomAssets")
	self.json = jk.Services and jk.Services:Get("HttpService")
	if not (self.http and self.http:IsAvailable()) then
		self.disabledReason = "no HTTP support"
		return
	end
	if not (self.fs and self.fs:IsAvailable()) then
		self.disabledReason = "no file access"
		return
	end
	if not (self.assets and self.assets:IsAvailable()) then
		self.disabledReason = "no custom asset support"
		return
	end
	-- Keep cache files in their own executor-managed folder, outside Jkrouzt's source/config workspace.
	-- Roblox's internal ContentProvider cache is not a general writable store for arbitrary downloaded images.
	local dir = tostring(self.cfg.CacheFolder or "JkrouztThumbCache")
	if dir == "" or dir:find("..", 1, true) or dir:find("\\", 1, true) then
		self.disabledReason = "invalid thumbnail cache folder"
		return
	end
	local okDir, dirResult = self.fs:Invoke("EnsureFolder", dir)
	if not okDir or dirResult ~= true then
		self.disabledReason = "cannot create/verify cache folder: " .. tostring(dirResult or "folder operation failed")
		return
	end
	self.dir = dir
	self.indexPath = dir .. "/index.json"
	self.hasRequest = self.http:Has("request")
	self.canDelete = self.fs:Has("delfile")
	self.canList = self.fs:Has("listfiles")
	self:_scan()
	self.ready = true
end

-- Adopt a cache file only when its deterministic name and file existence are both verified.
function Thumbs:_adoptFile(name, path)
	if type(name) ~= "string" or name:find("/", 1, true) or name:find("\\", 1, true) then
		return false
	end
	local hash, sizeText, extension = name:match("^t_(%x+)_(%d+)%.([%a]+)$")
	local size = tonumber(sizeText)
	if not hash or #hash ~= 16 or (extension ~= "png" and extension ~= "jpg") or not size or size < 1 then
		return false
	end
	if size > (self.cfg.MaxImageBytes or 524288) then
		return false
	end
	if self.files[hash] then
		return true
	end
	local okExists, exists = self.fs:Invoke("Exists", path)
	if not okExists or not exists then
		return false
	end
	self.files[hash] = { name = name, path = path, size = size, touched = 0 }
	self.fileCount = self.fileCount + 1
	self.bytes = self.bytes + size
	return true
end

-- The manifest makes cross-session cache reuse possible even when listfiles is not exposed by the executor.
function Thumbs:_loadIndex()
	if not self.json or not self.indexPath then
		return false
	end
	local okExists, exists = self.fs:Invoke("Exists", self.indexPath)
	if not okExists or not exists then
		return false
	end
	local okRead, raw = self.fs:Invoke("Read", self.indexPath)
	if not okRead or type(raw) ~= "string" then
		return false
	end
	local okDecode, data = pcall(function()
		return self.json:JSONDecode(raw)
	end)
	if not okDecode or type(data) ~= "table" or type(data.Files) ~= "table" then
		self.lastFailure = "thumbnail cache index is unreadable; a fresh index will be written"
		return false
	end
	for _, row in ipairs(data.Files) do
		if type(row) == "table" and type(row.Name) == "string" then
			local name = row.Name
			local path = self.dir .. "/" .. name
			if self:_adoptFile(name, path) then
				local file = self.files[name:match("^t_(%x+)_")]
				if file then
					file.touched = tonumber(row.Touched) or 0
					self.tick = math.max(self.tick, file.touched)
				end
			end
		end
	end
	return true
end

function Thumbs:_saveIndex()
	if not self.json or not self.indexPath then
		return false
	end
	local rows = {}
	for hash, file in pairs(self.files) do
		rows[#rows + 1] = { Hash = hash, Name = file.name, Touched = file.touched or 0 }
	end
	local okEncode, raw = pcall(function()
		return self.json:JSONEncode({ Version = 1, Files = rows })
	end)
	if not okEncode or type(raw) ~= "string" then
		self.indexWriteFailed = true
		return false
	end
	local okWrite = self.fs:Invoke("Write", self.indexPath, raw)
	local okRead, back = self.fs:Invoke("Read", self.indexPath)
	local success = okWrite and okRead and back == raw
	self.indexWriteFailed = not success
	return success
end

-- Re-adopt thumbnails left by a previous session, preferring the manifest and falling back to listfiles.
function Thumbs:_scan()
	self:_loadIndex()
	if not self.canList then
		return
	end
	local ok, list = self.fs:Invoke("List", self.dir)
	if not ok or type(list) ~= "table" then
		self.canList = false
		return
	end
	for _, path in ipairs(list) do
		local name = tostring(path):match("([^/\\]+)$")
		if name then
			self:_adoptFile(name, self.dir .. "/" .. name)
		end
	end
	if self.fileCount > 0 then
		self:_saveIndex()
	end
end

function Thumbs:IsReady()
	return self.ready
end

function Thumbs:Reason()
	return self.disabledReason
end

function Thumbs:_touch(file)
	self.tick = self.tick + 1
	file.touched = self.tick
	self:_saveIndex()
end

-- Frees space by really deleting the least recently used file. Returns true only when there is room afterwards.
function Thumbs:_makeRoom(size)
	local maxFiles = self.cfg.MaxFiles or 40
	local maxBytes = self.cfg.MaxBytes or 6291456
	while self.fileCount + 1 > maxFiles or self.bytes + size > maxBytes do
		if not self.canDelete then
			return false, "thumbnail cache is full and this executor cannot delete files"
		end
		local oldestHash, oldest
		for hash, file in pairs(self.files) do
			if not oldest or file.touched < oldest.touched then
				oldestHash, oldest = hash, file
			end
		end
		if not oldest then
			return false, "thumbnail cache limit reached"
		end
		local okDelete = self.fs:Invoke("Delete", oldest.path)
		local okExists, exists = self.fs:Invoke("Exists", oldest.path)
		if okDelete and okExists and exists == false then
			self.files[oldestHash] = nil
			self.fileCount = self.fileCount - 1
			self.bytes = self.bytes - oldest.size
			self.stats.evicted = self.stats.evicted + 1
			for url, entry in pairs(self.entries) do
				if entry.hash == oldestHash then
					self.entries[url] = nil
				end
			end
			self:_saveIndex()
		else
			-- The file is still there: do not claim eviction and do not keep trying.
			self.canDelete = false
			return false, "deleting a cache file did not work, so the cache stopped growing"
		end
	end
	return true
end

function Thumbs:_pump()
	local limit = self.cfg.MaxConcurrent or 2
	while self.active < limit and #self.queue > 0 do
		local job = table.remove(self.queue, 1)
		self.active = self.active + 1
		local released = false
		local function release()
			if released then
				return
			end
			released = true
			self.active = self.active - 1
			self:_pump()
		end
		-- A slot is never leaked, even if a request never returns.
		task.delay((self.cfg.TimeoutSeconds or 20) + 5, release)
		task.spawn(function()
			local ok = pcall(job, release)
			if not ok then
				release()
			end
		end)
	end
end

function Thumbs:_enqueue(job)
	self.queue[#self.queue + 1] = job
	self:_pump()
end

local function headerValue(response, name)
	local headers = type(response) == "table" and response.Headers
	if type(headers) ~= "table" then
		return nil
	end
	for key, value in pairs(headers) do
		if tostring(key):lower() == name then
			return tostring(value)
		end
	end
	return nil
end

function Thumbs:_fetch(url)
	if self.hasRequest then
		local ok, response = self.http:Invoke("Request", { Url = url, Method = "GET" })
		if not ok then
			return nil, "request failed"
		end
		if type(response) ~= "table" then
			return nil, "invalid response"
		end
		local status = tonumber(response.StatusCode)
		if status and (status < 200 or status >= 300) then
			return nil, "HTTP " .. tostring(status)
		end
		if type(response.Body) ~= "string" then
			return nil, "empty response"
		end
		local contentType = headerValue(response, "content-type")
		if contentType then
			local lowered = contentType:lower()
			if lowered:find("text/", 1, true) or lowered:find("json", 1, true) or lowered:find("html", 1, true) then
				return nil, "not an image (" .. contentType .. ")"
			end
		end
		return response.Body
	end
	local ok, body = self.http:Invoke("Get", url)
	if not ok or type(body) ~= "string" then
		return nil, "request failed"
	end
	return body
end

local function finishEntry(self, entry, state, uri, reason)
	if entry.done then
		return
	end
	entry.done = true
	entry.state = state
	entry.uri = uri
	entry.reason = reason
	entry.at = os.clock()
	if state == "failed" then
		self.stats.failed = self.stats.failed + 1
		self.lastFailure = tostring(reason or "thumbnail request failed")
	end
	local waiters = entry.waiters or {}
	entry.waiters = nil
	for _, callback in ipairs(waiters) do
		task.defer(callback, uri, reason)
	end
end

function Thumbs:_download(entry, release)
	local function fail(reason)
		finishEntry(self, entry, "failed", nil, reason)
		release()
	end
	local body, why = self:_fetch(entry.url)
	if entry.done then
		release()
		return
	end
	if not body then
		return fail(why or "download failed")
	end
	local size = #body
	local maxBytes = self.cfg.MaxImageBytes or 524288
	if size == 0 or size > maxBytes then
		return fail(string.format("image size %d bytes is outside the %d byte limit", size, maxBytes))
	end
	local kind = imageKind(body)
	if kind ~= "png" and kind ~= "jpeg" then
		return fail("unsupported image format (" .. tostring(kind or "unknown") .. ")")
	end
	local previous = self.files[entry.hash]
	if previous then
		-- A stale record for the same key (for example a file that could not be resolved): replace, never double count.
		self.files[entry.hash] = nil
		self.fileCount = self.fileCount - 1
		self.bytes = self.bytes - previous.size
	end
	local room, roomWhy = self:_makeRoom(size)
	if not room then
		self.stats.full = self.stats.full + 1
		return fail(roomWhy)
	end
	local name = string.format("t_%s_%d.%s", entry.hash, size, kind == "png" and "png" or "jpg")
	local path = self.dir .. "/" .. name
	local okWrite = self.fs:Invoke("Write", path, body)
	if not okWrite then
		return fail("could not write the cache file")
	end
	local okRead, back = self.fs:Invoke("Read", path)
	if not okRead or back ~= body then
		if self.canDelete then
			self.fs:Invoke("Delete", path)
		end
		return fail("cache file did not read back identically")
	end
	self.files[entry.hash] = { name = name, path = path, size = size, touched = 0 }
	self.fileCount = self.fileCount + 1
	self.bytes = self.bytes + size
	self:_touch(self.files[entry.hash])
	self.stats.downloaded = self.stats.downloaded + 1
	self:_saveIndex()
	local okAsset, uri = self.assets:Invoke("Resolve", path)
	if not okAsset or type(uri) ~= "string" then
		return fail("could not resolve the cached file as an asset")
	end
	finishEntry(self, entry, "ready", uri)
	release()
end

-- Resolve one image URL to a local asset URI. callback(uri | nil, reason) always runs asynchronously.
-- opts.roblox = true additionally allows the Roblox thumbnail hosts (game-icon fallback only).
function Thumbs:Resolve(rawUrl, callback, opts)
	if not self.ready then
		task.defer(callback, nil, self.disabledReason or "thumbnails unavailable")
		return
	end
	local n = normalizeUrl(rawUrl)
	if not n.Ok then
		self.stats.blocked = self.stats.blocked + 1
		task.defer(callback, nil, n.Reason or "invalid URL")
		return
	end
	local allowed = hostAllowed(n.Host, self.cfg.ScriptBloxHosts) or (opts and opts.roblox and hostAllowed(n.Host, self.cfg.RobloxHosts))
	if not allowed then
		self.stats.blocked = self.stats.blocked + 1
		self.blockedHosts[n.Host] = (self.blockedHosts[n.Host] or 0) + 1
		self.lastFailure = "image host not allowed: " .. n.Host
		task.defer(callback, nil, "image host not allowed: " .. n.Host)
		return
	end
	local entry = self.entries[n.Url]
	if entry then
		if entry.done and entry.state == "ready" then
			local file = self.files[entry.hash]
			if file then
				self:_touch(file)
			end
			self.stats.hits = self.stats.hits + 1
			task.defer(callback, entry.uri)
			return
		elseif entry.done then
			if os.clock() - (entry.at or 0) < (self.cfg.FailureRetrySeconds or 120) then
				task.defer(callback, nil, entry.reason)
				return
			end
			self.entries[n.Url] = nil
			entry = nil
		else
			entry.waiters[#entry.waiters + 1] = callback
			return
		end
	end
	local hash = hashUrl(n.Url)
	entry = { url = n.Url, hash = hash, waiters = { callback }, done = false }
	self.entries[n.Url] = entry
	local file = self.files[hash]
	if file then
		-- Already on disk from this or an earlier session.
		local okAsset, uri = self.assets:Invoke("Resolve", file.path)
		if okAsset and type(uri) == "string" then
			self:_touch(file)
			self.stats.hits = self.stats.hits + 1
			finishEntry(self, entry, "ready", uri)
			return
		end
	end
	task.delay(self.cfg.TimeoutSeconds or 20, function()
		finishEntry(self, entry, "failed", nil, "timed out")
	end)
	self:_enqueue(function(release)
		self:_download(entry, release)
	end)
end

-- Roblox game-icon fallback (only used when ScriptBlox gave no usable image). The response shape is unverified on Delta.
function Thumbs:ResolveGameIcon(gameId, callback)
	local id = tonumber(gameId)
	if not self.ready or not id or self.cfg.UseRobloxGameIconFallback == false or not self.json then
		task.defer(callback, nil, "game icon fallback unavailable")
		return
	end
	local known = self.iconUrls[id]
	if known == false then
		task.defer(callback, nil, "no game icon")
		return
	elseif type(known) == "string" then
		self:Resolve(known, callback, { roblox = true })
		return
	end
	local waiters = self.iconWaiters[id]
	if waiters then
		waiters[#waiters + 1] = callback
		return
	end
	self.iconWaiters[id] = { callback }
	self:_enqueue(function(release)
		local url = "https://thumbnails.roblox.com/v1/places/gameicons?placeIds=" .. tostring(id) .. "&returnPolicy=PlaceHolder&size=128x128&format=Png&isCircular=false"
		local ok, body = self.http:Invoke("Get", url)
		local imageUrl
		if ok and type(body) == "string" then
			local okDecode, data = pcall(function()
				return self.json:JSONDecode(body)
			end)
			local item = okDecode and type(data) == "table" and type(data.data) == "table" and data.data[1]
			if type(item) == "table" and type(item.imageUrl) == "string" and item.imageUrl ~= "" then
				imageUrl = item.imageUrl
			end
		end
		self.iconUrls[id] = imageUrl or false
		local pending = self.iconWaiters[id] or {}
		self.iconWaiters[id] = nil
		release()
		for _, waiter in ipairs(pending) do
			if imageUrl then
				self:Resolve(imageUrl, waiter, { roblox = true })
			else
				task.defer(waiter, nil, "no game icon")
			end
		end
	end)
end

-- Fill an ImageLabel from the first candidate that works. candidates: { {Url=...}, {GameId=...}, ... }.
-- onResult(true) when an image was applied, onResult(false, reason) when every candidate failed.
-- A card that was destroyed in the meantime is ignored. IsLoaded is never consulted.
function Thumbs:Bind(label, candidates, onResult)
	local index = 0
	local function try(lastReason)
		index = index + 1
		local candidate = candidates[index]
		if not candidate then
			if onResult and label.Parent then
				onResult(false, lastReason)
			end
			return
		end
		if not label.Parent then
			return
		end
		local function done(uri, reason)
			if not label.Parent then
				return
			end
			if uri then
				label.Image = uri
				self.stats.shown = self.stats.shown + 1
				if onResult then
					onResult(true)
				end
			else
				try(reason)
			end
		end
		if candidate.Url then
			self:Resolve(candidate.Url, done)
		elseif candidate.GameId then
			self:ResolveGameIcon(candidate.GameId, done)
		else
			try("empty candidate")
		end
	end
	try(nil)
end

function Thumbs:CacheSummary()
	return {
		Ready = self.ready,
		Files = self.fileCount,
		Bytes = self.bytes,
		MaxFiles = self.cfg.MaxFiles or 40,
		MaxBytes = self.cfg.MaxBytes or 6291456,
		CanDelete = self.canDelete,
		CanList = self.canList,
		Folder = self.dir,
		IndexPath = self.indexPath,
		IndexWriteFailed = self.indexWriteFailed,
		LastFailure = self.lastFailure,
		Stats = self.stats,
		BlockedHosts = self.blockedHosts,
	}
end

function Thumbs:StatusLine()
	if not self.ready then
		return "Thumbnails off: " .. tostring(self.disabledReason or "unavailable")
	end
	local s = self.stats
	local line = string.format("Thumbnails: %d shown, %d failed, cache %d/%d files (%d bytes)", s.shown, s.failed, self.fileCount, self.cfg.MaxFiles or 40, self.bytes)
	if s.blocked > 0 then
		local host
		for name in pairs(self.blockedHosts) do host = name; break end
		line = line .. string.format(", %d blocked%s", s.blocked, host and (" · " .. host) or "")
	end
	if self.indexWriteFailed then
		line = line .. " · cache index could not be saved"
	end
	if not self.canDelete then
		line = line .. " · no cache eviction support"
	end
	if self.lastFailure then
		line = line .. " · last issue: " .. tostring(self.lastFailure)
	end
	return line
end

-- Deletes every cache file this module knows about. Counts a file only when it is confirmed gone.
function Thumbs:ClearCache()
	if not self.ready then
		return 0, "Thumbnails are not available."
	end
	if not self.canDelete then
		return 0, "This executor cannot delete files."
	end
	local removed, failed = 0, 0
	for hash, file in pairs(self.files) do
		local okDelete = self.fs:Invoke("Delete", file.path)
		local okExists, exists = self.fs:Invoke("Exists", file.path)
		if okDelete and okExists and exists == false then
			self.files[hash] = nil
			self.fileCount = self.fileCount - 1
			self.bytes = self.bytes - file.size
			removed = removed + 1
		else
			failed = failed + 1
		end
	end
	self.entries = {}
	if removed > 0 then
		self:_saveIndex()
	end
	if self.indexPath then
		local okIndexExists, indexExists = self.fs:Invoke("Exists", self.indexPath)
		if okIndexExists and indexExists then
			local okIndexDelete = self.fs:Invoke("Delete", self.indexPath)
			local okVerify, stillExists = self.fs:Invoke("Exists", self.indexPath)
			if not (okIndexDelete and okVerify and stillExists == false) then
				failed = failed + 1
			end
		end
	end
	if failed > 0 then
		return removed, tostring(failed) .. " file(s) could not be deleted."
	end
	return removed
end

return Thumbs
