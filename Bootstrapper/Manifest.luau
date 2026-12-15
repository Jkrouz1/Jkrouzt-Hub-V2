-- Strict release-manifest validation. Paths are relative, normalized, and traversal-free.
local Manifest = {}
local function validPath(path)
    if type(path) ~= "string" or path == "" or #path > 240 or path:sub(-1) == "/" or path:find("//", 1, true) then return false end
    if path:sub(1,1) == "/" or path:find("\\", 1, true) or path:find(":", 1, true) then return false end
    for part in path:gmatch("[^/]+") do
        if part == "." or part == ".." or part == "" then return false end
        if not part:match("^[%w%._%-]+$") then return false end
    end
    return true
end
function Manifest.validate(data, expectedTag)
    if type(data) ~= "table" then return false, "manifest must be an object" end
    if data.schema ~= 1 then return false, "unsupported manifest schema" end
    if data.product ~= "Jkrouzt Hub V2" then return false, "unexpected product identity" end
    if type(data.version) ~= "string" or not data.version:match("^%d+%.%d+%.%d+[%w%.%-]*$") then
        return false, "invalid runtime version"
    end
    if type(data.channel) ~= "string" or data.channel == "" then return false, "missing release channel" end
    local tag = expectedTag or data.tag
    if type(tag) ~= "string" or not tag:match("^[%w%.%-]+$") or data.tag ~= tag then return false, "release tag mismatch" end
    if data.bootstrapperVersion ~= "5.6.0" then return false, "unsupported bootstrapper manifest version" end
    if type(data.files) ~= "table" or #data.files == 0 or #data.files > 2000 then return false, "manifest file count is invalid" end
    local expectedBase = "https://raw.githubusercontent.com/Jkrouz1/Jkrouzt-Hub-V2/refs/tags/" .. tag .. "/"
    local seen, entryCount = {}, 0
    for index, entry in ipairs(data.files) do
        entryCount = entryCount + 1
        if type(entry) ~= "table" then return false, "file entry " .. index .. " must be an object" end
        if not validPath(entry.path) then return false, "unsafe file path at entry " .. index end
        local managed = entry.path == "Jkrouzt.bundle.luau"
            or entry.path:sub(1, 7) == "Assets/"
            or entry.path:sub(1, 19) == "BootstrapperAssets/"
        if not managed then return false, "manifest path is outside managed runtime directories: " .. entry.path end
        if seen[entry.path] then return false, "duplicate file path: " .. entry.path end
        seen[entry.path] = true
        if type(entry.url) ~= "string" or entry.url ~= expectedBase .. entry.path then return false, "URL is not pinned to the approved release tag for " .. entry.path end
        if type(entry.bytes) ~= "number" or entry.bytes < 0 or entry.bytes % 1 ~= 0 then return false, "invalid byte size for " .. entry.path end
        if type(entry.sha256) ~= "string" or not entry.sha256:match("^[%x]+$") or #entry.sha256 ~= 64 then return false, "invalid SHA-256 for " .. entry.path end
        if entry.required ~= nil and type(entry.required) ~= "boolean" then return false, "invalid required flag for " .. entry.path end
    end
    if data.entrypoint ~= "Jkrouzt.bundle.luau" or not seen[data.entrypoint] then return false, "entrypoint is not the approved runtime bundle" end
    return true, { count = entryCount, paths = seen }
end
return Manifest
