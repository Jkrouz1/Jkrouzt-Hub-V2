-- Bootstrapper environment adapter. All executor-specific APIs are probed, never assumed.
local Environment = {}
Environment.__index = Environment
local function globalValue(name)
    local ok, value = pcall(function() return getfenv(0)[name] end)
    return ok and value or nil
end
local function global(name)
    local value = globalValue(name)
    return type(value) == "function" and value or nil
end
function Environment.new(overrides)
    overrides = overrides or {}
    local self = { raw = overrides }
    local synLib = globalValue("syn")
    self.request = overrides.request or global("request") or global("http_request")
        or (type(synLib) == "table" and type(synLib.request) == "function" and synLib.request or nil)
    self.writefile = overrides.writefile or global("writefile")
    self.readfile = overrides.readfile or global("readfile")
    self.isfile = overrides.isfile or global("isfile")
    self.makefolder = overrides.makefolder or global("makefolder")
    self.isfolder = overrides.isfolder or global("isfolder")
    self.delfile = overrides.delfile or global("delfile")
    self.listfiles = overrides.listfiles or global("listfiles")
    self.hash = overrides.hash
    if not self.hash then
        local cryptLib = globalValue("crypt")
        local synCrypt = type(synLib) == "table" and synLib.crypt or nil
        local hashFunction = type(cryptLib) == "table" and cryptLib.hash or nil
            or (type(synCrypt) == "table" and synCrypt.hash or nil)
            or global("sha256")
        if type(hashFunction) == "function" then
            self.hash = function(data)
                local ok, result = pcall(hashFunction, data, "sha256")
                if ok then return result end
                return hashFunction(data)
            end
        end
    end
    self.httpGet = overrides.httpGet
    if not self.httpGet then
        local ok, httpMethod = pcall(function() return game and game.HttpGet end)
        if ok and type(httpMethod) == "function" then
            self.httpGet = function(url) return game:HttpGet(url) end
        end
    end
    self.jsonDecode = overrides.jsonDecode or function(body)
        return game:GetService("HttpService"):JSONDecode(body)
    end
    self.jsonEncode = overrides.jsonEncode or function(value)
        return game:GetService("HttpService"):JSONEncode(value)
    end
    self.wait = overrides.wait or task.wait
    self.clock = overrides.clock or os.clock
    self.spawn = overrides.spawn or task.spawn
    self.capabilities = {
        http = type(self.request) == "function" or type(self.httpGet) == "function",
        read = type(self.readfile) == "function" and type(self.isfile) == "function",
        write = type(self.writefile) == "function" and type(self.makefolder) == "function",
        hash = type(self.hash) == "function",
        delete = type(self.delfile) == "function",
        folderCheck = type(self.isfolder) == "function",
    }
    self.capabilities.installation = self.capabilities.read and self.capabilities.write
    return setmetatable(self, Environment)
end
function Environment:ensureFolder(path)
    if type(self.makefolder) ~= "function" then return false, "makefolder unavailable" end
    if self.isfolder then
        local ok, exists = pcall(self.isfolder, path)
        if ok and exists then return true end
    end
    local ok, err = pcall(self.makefolder, path)
    if ok then return true end
    -- Some executors error when a folder already exists; verify before failing.
    if self.isfolder then
        local checkOk, exists = pcall(self.isfolder, path)
        if checkOk and exists then return true end
    end
    return false, tostring(err)
end
function Environment:write(path, body)
    local ok, err = pcall(self.writefile, path, body)
    if not ok then return false, tostring(err) end
    return true
end
function Environment:read(path)
    local ok, body = pcall(self.readfile, path)
    if not ok then return nil, tostring(body) end
    return body
end
function Environment:exists(path)
    if not self.isfile then return false end
    local ok, result = pcall(self.isfile, path)
    return ok and result == true
end
function Environment:remove(path)
    if not self.delfile then return false, "delfile unavailable" end
    local ok, err = pcall(self.delfile, path)
    return ok, ok and nil or tostring(err)
end
return Environment
