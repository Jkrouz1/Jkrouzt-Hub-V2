-- HTTPS-only HTTP adapter. This adapter consumes complete response bodies;
-- executor APIs used here do not expose a portable streaming interface.
local HttpClient = {}

function HttpClient.new(env, options)
    options = options or {}
    return setmetatable({
        env = env,
        timeout = tonumber(options.timeout) or 45,
    }, { __index = HttpClient })
end

function HttpClient:get(url)
    if type(url) ~= "string" or not url:match("^https://") then
        return nil, "only HTTPS URLs are allowed"
    end

    if self.env.request then
        local ok, response = pcall(self.env.request, {
            Url = url, Method = "GET", Timeout = self.timeout,
        })
        if not ok then
            return nil, "HTTP request failed: " .. tostring(response)
        end
        if type(response) ~= "table" then
            return nil, "HTTP adapter returned an invalid response"
        end

        local status = tonumber(
            response.StatusCode or response.Status or response.status_code
        )
        local body = response.Body or response.body

        if not status then return nil, "HTTP response did not include a status code" end
        if status < 200 or status >= 300 then
            return nil, "HTTP status " .. tostring(status)
        end
        if type(body) ~= "string" then
            return nil, "HTTP response body is not a string"
        end
        return body
    end

    if type(self.env.httpGet) == "function" then
        local ok, body = pcall(self.env.httpGet, url)
        if not ok then return nil, "HTTP GET failed: " .. tostring(body) end
        if type(body) ~= "string" or #body == 0 then
            return nil, "HTTP GET returned an empty body"
        end
        return body
    end

    return nil, "no supported HTTP transport"
end

return HttpClient
