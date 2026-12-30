-- Bounded-retry downloader. HTTP adapters currently return complete response bodies,
-- so progress is per completed file (not streamed byte progress).
local Downloader = {}

function Downloader.new(http, env, options)
    options = options or {}
    return setmetatable({
        http = http,
        env = env,
        retries = math.max(0, tonumber(options.retries) or 3),
        backoff = tonumber(options.backoff) or 0.75,
    }, { __index = Downloader })
end

function Downloader:fetch(url, expectedBytes, progress, label)
    local lastError = "request not attempted"
    for attempt = 1, self.retries + 1 do
        local body, err = self.http:get(url)
        if type(body) == "string" then
            if expectedBytes == nil or #body == expectedBytes then
                if progress then pcall(progress, #body, expectedBytes or #body, label) end
                return body
            end
            lastError = string.format(
                "size mismatch: expected %s bytes, received %d",
                tostring(expectedBytes), #body
            )
        else
            lastError = tostring(err or "empty or invalid HTTP response")
        end
        if attempt <= self.retries then
            self.env.wait(self.backoff * attempt)
        end
    end
    return nil, lastError
end

return Downloader
