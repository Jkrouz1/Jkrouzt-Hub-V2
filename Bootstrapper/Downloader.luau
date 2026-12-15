local Downloader = {}
function Downloader.new(http, env, options)
    options = options or {}
    return setmetatable({ http = http, env = env, retries = options.retries or 2, backoff = options.backoff or 0.6 }, { __index = Downloader })
end
function Downloader:fetch(url, expectedBytes, progress, label)
    local lastError
    for attempt = 1, self.retries + 1 do
        local body, err = self.http:get(url)
        if body and (expectedBytes == nil or #body == expectedBytes) then
            if progress then progress(#body, expectedBytes or #body, label) end
            return body
        end
        lastError = err or string.format("size mismatch: expected %s, received %d", tostring(expectedBytes), body and #body or 0)
        if attempt <= self.retries then self.env.wait(self.backoff * attempt) end
    end
    return nil, lastError
end
return Downloader
