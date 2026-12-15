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
        root = options.root or "Jkrouzt", busy = false, cancelled = false }, { __index = Installer })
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
    local files, totalBytes, downloadedBytes = {}, 0, 0
    for _, entry in ipairs(checked.manifest.files) do totalBytes = totalBytes + entry.bytes end
    for index, entry in ipairs(checked.manifest.files) do
        if self.cancelled then return finish(false, "operation cancelled before commit") end
        local body, fetchErr = self.downloader:fetch(entry.url, entry.bytes, nil, entry.path)
        if not body then
            if entry.required ~= false then return finish(false, "download failed for " .. entry.path .. ": " .. tostring(fetchErr)) end
        else
            files[#files + 1] = { entry = entry, body = body }
            downloadedBytes = downloadedBytes + #body
        end
        report(callback, "Downloading", totalBytes > 0 and downloadedBytes / totalBytes * 0.68 or index / #checked.manifest.files * 0.68,
            string.format("Downloaded %d of %d files", index, #checked.manifest.files))
    end
    if self.cancelled then return finish(false, "operation cancelled before staging") end
    report(callback, "Verifying", 0.72, "Verifying release payload")
    for index, item in ipairs(files) do
        local verified, verifyErr = Integrity.verify(self.env, item.body, item.entry.bytes, item.entry.sha256)
        if not verified then return finish(false, item.entry.path .. " verification failed: " .. tostring(verifyErr)) end
        report(callback, "Verifying", 0.72 + 0.12 * index / #files, "Verified " .. item.entry.path)
    end
    local transaction = Transaction.new(self.env, self.root)
    local begun, beginErr = transaction:begin()
    if not begun then return finish(false, beginErr) end
    report(callback, "Staging", 0.86, "Staging verified files")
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
