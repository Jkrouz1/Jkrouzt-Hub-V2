
--[[
    JKROUZT HUB V2
    PRE-BOOTSTRAP ASSET LOADER
    Bootstrapper V5.6.0

    Execution:
      1. Initialize environment
      2. Download bootstrapper assets
      3. Validate assets
      4. Download bootstrapper source
      5. Execute bootstrapper
]]

local RELEASE_TAG = "hub-v2.24.5"

local BASE_URL =
    "https://raw.githubusercontent.com/Jkrouz1/Jkrouzt-Hub-V2/refs/tags/"
    .. RELEASE_TAG .. "/"

local ASSET_DIR = "JkrouztBootstrap/assets"
local BOOTSTRAPPER_PATH = "JkrouztBootstrap/bootstrapper.luau"

local ASSETS = {
    {
        name = "jk-mark.png",
        path = ASSET_DIR .. "/jk-mark.png",
        bytes = 145466,
        sha256 = "d4dc8110189173ff86b724372bc68f082b677ec9bf58dd5c70256aa87bd47387",
    },
    {
        name = "geometric-overlay.png",
        path = ASSET_DIR .. "/geometric-overlay.png",
        bytes = 1350409,
        sha256 = "548b6250a765aec701ab5c8907a4585fbbd91a756781f840d1e4288bea1c4821",
    },
    {
        name = "wordmark-lockup.png",
        path = ASSET_DIR .. "/wordmark-lockup.png",
        bytes = 77895,
        sha256 = "be9dff9140533dd38d3230b78a671800f70c41ee71fd75e2d8237c257c7c2903",
    },
}

local function log(message)
    print("[Jkrouzt Pre-Bootstrap] " .. tostring(message))
end

local function getGlobal(name)
    local ok, value = pcall(function()
        return getfenv(0)[name]
    end)

    if ok then
        return value
    end

    return nil
end

-- HTTP adapter
local requestFn =
    getGlobal("request")
    or getGlobal("http_request")

local synLib = getGlobal("syn")

if not requestFn and type(synLib) == "table" then
    requestFn = synLib.request
end

local function httpGet(url)
    if type(requestFn) == "function" then
        local ok, response = pcall(requestFn, {
            Url = url,
            Method = "GET",
        })

        if not ok or type(response) ~= "table" then
            return nil, tostring(response)
        end

        local status = response.StatusCode or response.Status

        if status and (status < 200 or status >= 300) then
            return nil, "HTTP status " .. tostring(status)
        end

        local body = response.Body or response.body

        if type(body) ~= "string" then
            return nil, "Invalid HTTP response body"
        end

        return body
    end

    if game and type(game.HttpGet) == "function" then
        local ok, body = pcall(function()
            return game:HttpGet(url)
        end)

        if ok and type(body) == "string" then
            return body
        end

        return nil, tostring(body)
    end

    return nil, "No supported HTTP method"
end

-- Filesystem adapter
local isfileFn = getGlobal("isfile")
local isfolderFn = getGlobal("isfolder")
local makefolderFn = getGlobal("makefolder")
local readfileFn = getGlobal("readfile")
local writefileFn = getGlobal("writefile")

local function ensureFolder(path)
    if type(isfolderFn) == "function" then
        local ok, exists = pcall(isfolderFn, path)
        if ok and exists then
            return true
        end
    end

    local ok, err = pcall(makefolderFn, path)

    if ok then
        return true
    end

    -- Verify in case the folder already exists.
    if type(isfolderFn) == "function" then
        local checkOk, exists = pcall(isfolderFn, path)
        if checkOk and exists then
            return true
        end
    end

    return false, tostring(err)
end

-- SHA-256 adapter
local function getHash(data)
    local cryptLib = getGlobal("crypt")
    local synCrypt = type(synLib) == "table" and synLib.crypt

    local hashFn =
        type(cryptLib) == "table" and cryptLib.hash
        or type(synCrypt) == "table" and synCrypt.hash
        or getGlobal("sha256")

    if type(hashFn) ~= "function" then
        return nil
    end

    local ok, result = pcall(hashFn, data, "sha256")

    if ok and type(result) == "string" then
        return string.lower(result)
    end

    return nil
end

local function validate(data, asset)
    if type(data) ~= "string" then
        return false
    end

    if #data ~= asset.bytes then
        return false
    end

    local hash = getHash(data)

    if hash and hash ~= asset.sha256 then
        return false
    end

    return true
end

-- Download with retries
local function downloadAsset(asset)
    local url = BASE_URL .. "BootstrapperAssets/" .. asset.name

    -- Reuse existing valid asset.
    if type(isfileFn) == "function"
        and type(readfileFn) == "function" then

        local ok, existing = pcall(function()
            if isfileFn(asset.path) then
                return readfileFn(asset.path)
            end
        end)

        if ok and validate(existing, asset) then
            log("Cached: " .. asset.name)
            return true
        end
    end

    for attempt = 1, 3 do
        log("Downloading " .. asset.name
            .. " (" .. attempt .. "/3)")

        local body, err = httpGet(url)

        if body and validate(body, asset) then
            local ok, writeError = pcall(
                writefileFn,
                asset.path,
                body
            )

            if ok then
                -- Verify persisted file.
                local readOk, saved = pcall(readfileFn, asset.path)

                if readOk and validate(saved, asset) then
                    log("Verified: " .. asset.name)
                    return true
                end

                err = "Saved asset verification failed"
            else
                err = tostring(writeError)
            end
        else
            err = err or "Asset integrity check failed"
        end

        log("Retry required: " .. tostring(err))

        if task and task.wait then
            task.wait(attempt)
        end
    end

    return false, "Failed to download " .. asset.name
end

-- ==================================================
-- INITIALIZATION
-- ==================================================

log("Initializing environment...")

if type(requestFn) ~= "function"
    and not (game and type(game.HttpGet) == "function") then
    error("HTTP capability unavailable")
end

if type(makefolderFn) ~= "function"
    or type(writefileFn) ~= "function"
    or type(isfileFn) ~= "function"
    or type(readfileFn) ~= "function" then
    error("Required filesystem capabilities unavailable")
end

local folderOk, folderError = ensureFolder("JkrouztBootstrap")

if not folderOk then
    error("Cannot create bootstrap directory: " .. tostring(folderError))
end

folderOk, folderError = ensureFolder(ASSET_DIR)

if not folderOk then
    error("Cannot create asset directory: " .. tostring(folderError))
end

-- ==================================================
-- ASSET PRELOAD
-- ==================================================

log("Starting asset preload...")

for index, asset in ipairs(ASSETS) do
    log("Asset " .. index .. "/" .. #ASSETS)

    local success, err = downloadAsset(asset)

    if not success then
        error("Asset preload failed: " .. tostring(err))
    end
end

log("All Bootstrapper assets are ready.")

-- ==================================================
-- BOOTSTRAPPER DOWNLOAD
-- ==================================================

log("Downloading Bootstrapper V5.6.0...")

local bootstrapperSource, bootstrapperError =
    httpGet(BASE_URL .. "bootstrapper.luau")

if type(bootstrapperSource) ~= "string"
    or #bootstrapperSource == 0 then
    error("Bootstrapper download failed: "
        .. tostring(bootstrapperError))
end

pcall(
    writefileFn,
    BOOTSTRAPPER_PATH,
    bootstrapperSource
)

log("Bootstrapper source downloaded.")
log("Launching Bootstrapper V5.6.0...")

-- ==================================================
-- EXECUTION
-- ==================================================

local compiler = getGlobal("loadstring")

if type(compiler) ~= "function" then
    error("loadstring unavailable")
end

local compiled, compileError = compiler(bootstrapperSource)

if type(compiled) ~= "function" then
    error("Bootstrapper compilation failed: "
        .. tostring(compileError))
end

return compiled()
