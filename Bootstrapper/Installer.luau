local Environment = require("Environment")
local HttpClient = require("HttpClient")
local Manifest = require("Manifest")
local Integrity = require("Integrity")
local Downloader = require("Downloader")
local Transaction = require("Transaction")
local ReleaseManager = require("ReleaseManager")
local Installer = {}
local function report(callback, state, progress, message)
    if callback then pcall(callback, state, progress, message) end
end
function Installer.new(options)
    options = options or {}
    local env = Environment.new(options.environment)
    local http = HttpClient.new(env, options.http)
    return setmetatable({ env = env, http = http, downloader = Downloader.new(http, env, options.download),
        releases = ReleaseManager.new(http, env, Manifest, { manifestUrl = options.manifestUrl, tag = options.tag, root = options.root }),
        root = options.root or "Jkrouzt", downloadOptions = options.download or {}, busy = false, cancelled = false }, { __index = Installer })
end
function Installer:check()
    local caps = self.env.capabilities
    if not caps.http then return nil, "HTTP capability unavailable" end
    if not caps.installation then return nil, "filesystem read/write capabilities unavailable" end
    if not caps.hash then return nil, "SHA-256 capability unavailable" end
    if not caps.delete then return nil, "delfile capability required for safe rollback" end
    if not caps.folderCheck then return nil, "isfolder capability required for safe directory handling" end
    local recovered, recoveryMessage = Transaction.recover(self.env, self.root)
    if not recovered then return nil, recoveryMessage end
    local manifest, err = self.releases:getManifest()
    if not manifest then return nil, err end
    local installed, installedErr = self.releases:getInstalledVersion()
    if installedErr then return nil, installedErr end
    local comparison = installed and ReleaseManager.compareVersions(manifest.version, installed) or nil
    if installed and comparison == nil then return nil, "installed version metadata is invalid; repair the installation before updating" end
    return { manifest = manifest, installedVersion = installed, latestVersion = manifest.version,
        state = not installed and "FreshInstall" or (comparison > 0 and "UpdateAvailable" or "Installed"), capabilities = caps }
end
function Installer:cancel() self.cancelled = true end
function Installer:run(mode, callback)
    if self.busy then return false, "another installation operation is active" end
    if mode ~= "install" and mode ~= "update" then return false, "operation must be install or update" end
    self.busy, self.cancelled = true, false
    local function finish(ok, err)
        self.busy = false
        report(callback, ok and "Completed" or "Error", 1, err or (ok and "Installation complete" or "Installation failed"))
        return ok, err
    end
    local checked, checkErr = self:check()
    if not checked then return finish(false, checkErr) end
    if mode == "install" and checked.installedVersion then return finish(false, "installation already exists; use update") end
    if mode == "update" and not checked.installedVersion then return finish(false, "no existing installation; use install") end
    if mode == "update" and checked.state ~= "UpdateAvailable" then return finish(false, "installed version is already current or newer") end
    report(callback, "Downloading", 0, "Preparing release " .. checked.latestVersion)

    local files, totalBytes, completedBytes = {}, 0, 0
    local queue = {}
    local cacheRoot = "JkrouztBootstrap/cache/" .. checked.latestVersion
    local cacheReady = self.env:ensureFolder("JkrouztBootstrap")
    if cacheReady then cacheReady = self.env:ensureFolder("JkrouztBootstrap/cache") end
    if cacheReady then cacheReady = self.env:ensureFolder(cacheRoot) end

    for _, entry in ipairs(checked.manifest.files) do
        totalBytes = totalBytes + entry.bytes
    end

    local function validBody(body, entry)
        local valid, verifyErr = Integrity.verify(
            self.env, body, entry.bytes, entry.sha256
        )
        return valid, verifyErr
    end

    -- First reuse already-installed files. This is what makes a workspace that
    -- already contains the exact release payload fast instead of re-downloading it.
    for _, entry in ipairs(checked.manifest.files) do
        if self.cancelled then
            return finish(false, "operation cancelled; verified files retained")
        end

        local installedPath = self.root .. "/" .. entry.path
        local localBody
        if self.env:exists(installedPath) then
            localBody = self.env:read(installedPath)
        end

        if localBody then
            local valid = validBody(localBody, entry)
            if valid then
                -- Already-installed bytes are already in their final location.
                -- Do not stage or rewrite them; this avoids two large filesystem
                -- writes for every unchanged file during a repair/fresh bootstrap.
                completedBytes = completedBytes + #localBody
                report(callback, "Downloading",
                    totalBytes > 0 and completedBytes / totalBytes * 0.68 or 0.68,
                    "Already present and verified: " .. entry.path)
            else
                queue[#queue + 1] = entry
            end
        else
            queue[#queue + 1] = entry
        end
    end

    -- Reuse verified cache entries before issuing network requests.
    local pending = {}
    for _, entry in ipairs(queue) do
        local cachePath = cacheRoot .. "/" .. entry.sha256 .. ".bin"
        local cached
        if cacheReady and self.env:exists(cachePath) then
            cached = self.env:read(cachePath)
        end
        if cached then
            local valid = validBody(cached, entry)
            if valid then
                files[#files + 1] = { entry = entry, body = cached, source = "cache" }
                completedBytes = completedBytes + #cached
                report(callback, "Downloading",
                    totalBytes > 0 and completedBytes / totalBytes * 0.68 or 0.68,
                    "Reused verified cached file: " .. entry.path)
            else
                self.env:remove(cachePath)
                pending[#pending + 1] = entry
            end
        else
            pending[#pending + 1] = entry
        end
    end

    -- Bounded worker pool. Executor request() calls are synchronous, but separate
    -- task workers allow up to N independent files to transfer concurrently.
    local concurrency = math.max(1, math.min(4,
        tonumber(self.downloadOptions and self.downloadOptions.concurrency) or 3))
    local nextIndex, active, failed = 1, 0, nil
    local function worker()
        while true do
            if self.cancelled or failed then return end
            local index = nextIndex
            nextIndex = nextIndex + 1
            local entry = pending[index]
            if not entry then return end

            local body, fetchErr = self.downloader:fetch(
                entry.url, entry.bytes, nil, entry.path
            )
            if body then
                local valid, verifyErr = validBody(body, entry)
                if not valid then
                    body = nil
                    fetchErr = verifyErr
                end
            end

            if body then
                local cachePath = cacheRoot .. "/" .. entry.sha256 .. ".bin"
                if cacheReady then
                    local cacheOk, cacheErr = self.env:write(cachePath, body)
                    if not cacheOk then
                        report(callback, "Downloading",
                            totalBytes > 0 and completedBytes / totalBytes * 0.68 or 0,
                            "Cache unavailable for " .. entry.path .. ": " .. tostring(cacheErr))
                    end
                end
                table.insert(files, { entry = entry, body = body, source = "network" })
                completedBytes = completedBytes + #body
                report(callback, "Downloading",
                    totalBytes > 0 and completedBytes / totalBytes * 0.68 or 0.68,
                    "Downloaded and verified: " .. entry.path)
            elseif entry.required ~= false then
                failed = "download failed for " .. entry.path .. ": " .. tostring(fetchErr)
                return
            else
                report(callback, "Downloading",
                    totalBytes > 0 and completedBytes / totalBytes * 0.68 or 0,
                    "Optional file unavailable: " .. entry.path)
            end
        end
    end

    local workerCount = math.min(concurrency, #pending)
    for _ = 1, workerCount do
        active = active + 1
        self.env.spawn(function()
            local ok, workerErr = pcall(worker)
            if not ok and not failed then failed = tostring(workerErr) end
            active = active - 1
        end)
    end

    while active > 0 do
        if self.cancelled then
            -- Workers stop before claiming another file; in-flight HTTP calls
            -- finish according to the executor's request timeout.
        end
        self.env.wait(0.1)
    end

    if self.cancelled then
        return finish(false, "operation cancelled; verified local and cached files retained")
    end
    if failed then return finish(false, failed) end

    table.sort(files, function(a, b) return a.entry.path < b.entry.path end)
    if self.cancelled then return finish(false, "operation cancelled before staging") end
    report(callback, "Verifying", 0.72,
        #files == 0 and "All release files already exist and are verified" or "Verifying changed release payload")
    for index, item in ipairs(files) do
        local verified, verifyErr = Integrity.verify(self.env, item.body, item.entry.bytes, item.entry.sha256)
        if not verified then return finish(false, item.entry.path .. " verification failed: " .. tostring(verifyErr)) end
        report(callback, "Verifying", 0.72 + 0.12 * index / #files, "Verified " .. item.entry.path)
    end
    local transaction = Transaction.new(self.env, self.root)
    local begun, beginErr = transaction:begin()
    if not begun then return finish(false, beginErr) end
    report(callback, "Staging", 0.86,
        #files == 0 and "No payload writes needed; recording installation" or "Staging changed verified files")
    for index, item in ipairs(files) do
        if self.cancelled then return finish(false, "operation cancelled before commit") end
        local staged, stageErr = transaction:stageFile(item.entry.path, item.body)
        if not staged then
            local _, cleanupErr = transaction:cleanup()
            return finish(false, tostring(stageErr) .. (cleanupErr and ("; staging cleanup warning: " .. tostring(cleanupErr)) or ""))
        end
        report(callback, "Staging", 0.86 + 0.07 * index / #files, "Staged " .. item.entry.path)
    end
    local installRecord = self.env.jsonEncode({ product = "Jkrouzt Hub V2", version = checked.latestVersion, channel = checked.manifest.channel, installedAt = os.time and os.time() or 0 })
    local stagedRecord, recordErr = transaction:stageFile(".jkrouzt-install.json", installRecord)
    if not stagedRecord then
        local _, cleanupErr = transaction:cleanup()
        return finish(false, tostring(recordErr) .. (cleanupErr and ("; staging cleanup warning: " .. tostring(cleanupErr)) or ""))
    end
    if self.cancelled then
        local _, cleanupErr = transaction:cleanup()
        return finish(false, "operation cancelled before commit" .. (cleanupErr and ("; staging cleanup warning: " .. tostring(cleanupErr)) or ""))
    end
    report(callback, "Committing", 0.96, "Committing verified installation")
    local committed, commitErr = transaction:commit()
    if not committed then
        local rolledBack, rollbackErr = transaction:rollback()
        if rolledBack then transaction:cleanup() end
        return finish(false, tostring(commitErr) .. (rolledBack and " (previous files restored)" or "; rollback incomplete: " .. tostring(rollbackErr)))
    end
    local cleaned, cleanupErr = transaction:cleanup()
    if not cleaned then
        -- The installation is committed; cleanup residue is diagnostic, not a reason to roll back.
        report(callback, "Completed", 1, "Installed; temporary cleanup warning: " .. tostring(cleanupErr))
    end
    return finish(true, "Jkrouzt Hub V2 " .. checked.latestVersion .. " installed")
end
return Installer
