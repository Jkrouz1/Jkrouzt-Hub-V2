local Integrity = {}
local function normalizeHex(value)
    if type(value) ~= "string" then return nil end
    value = value:lower():gsub("^sha256[:%-]", ""):gsub("%s+", "")
    if value:match("^[%x]+$") and #value == 64 then return value end
    return nil
end
function Integrity.verify(env, body, expectedBytes, expectedHash)
    if type(body) ~= "string" then return false, "download body is not a string" end
    if #body ~= expectedBytes then return false, string.format("size mismatch: expected %d, received %d", expectedBytes, #body) end
    if type(env.hash) ~= "function" then return false, "SHA-256 capability unavailable" end
    local ok, digest = pcall(env.hash, body)
    if not ok then return false, "SHA-256 failed: " .. tostring(digest) end
    digest = normalizeHex(digest)
    if not digest then return false, "hash API returned an unsupported SHA-256 format" end
    if digest ~= expectedHash:lower() then return false, "SHA-256 mismatch" end
    return true
end
return Integrity
