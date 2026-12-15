local ReleaseManager = {}
function ReleaseManager.new(http, env, manifestModule, options)
    return setmetatable({ http = http, env = env, manifest = manifestModule, manifestUrl = options.manifestUrl, tag = options.tag, root = options.root or "Jkrouzt" }, { __index = ReleaseManager })
end
function ReleaseManager:getManifest()
    local body, err = self.http:get(self.manifestUrl)
    if not body then return nil, err end
    local ok, data = pcall(self.env.jsonDecode, body)
    if not ok then return nil, "manifest JSON decode failed: " .. tostring(data) end
    local valid, detail = self.manifest.validate(data, self.tag)
    if not valid then return nil, detail end
    return data
end
function ReleaseManager.compareVersions(left, right)
    local function parts(value)
        if type(value) ~= "string" then return nil end
        local major, minor, patch, suffix = value:match("^(%d+)%.(%d+)%.(%d+)(.*)$")
        if not major then return nil end
        return { tonumber(major), tonumber(minor), tonumber(patch), suffix or "" }
    end
    local a, b = parts(left), parts(right)
    if not a or not b then return nil end
    for index = 1, 3 do
        if a[index] ~= b[index] then return a[index] > b[index] and 1 or -1 end
    end
    if a[4] == b[4] then return 0 end
    if a[4] == "" then return 1 end
    if b[4] == "" then return -1 end
    return a[4] > b[4] and 1 or -1
end
function ReleaseManager:getInstalledVersion()
    local path = self.root .. "/.jkrouzt-install.json"
    if not self.env:exists(path) then return nil end
    local body, readErr = self.env:read(path)
    if type(body) ~= "string" then return nil, "cannot read installation metadata: " .. tostring(readErr) end
    local ok, data = pcall(self.env.jsonDecode, body)
    if not ok or type(data) ~= "table" or data.product ~= "Jkrouzt Hub V2"
        or type(data.version) ~= "string" or not data.version:match("^%d+%.%d+%.%d+[%w%.%-]*$") then
        return nil, "installation metadata is invalid; manual repair is required"
    end
    return data.version
end
return ReleaseManager
