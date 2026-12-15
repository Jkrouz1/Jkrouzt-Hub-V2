-- Jkrouzt Hub V2 hosted entry point. The public GitHub main branch is the source for this launcher.
-- Run with: loadstring(game:HttpGet("https://raw.githubusercontent.com/Jkrouz1/Jkrouzt-Hub-V2/main/bootstrap.luau"))()
local BASE_URL = "https://raw.githubusercontent.com/Jkrouz1/Jkrouzt-Hub-V2/main"

local source = game:HttpGet(BASE_URL .. "/loader.luau")
if type(source) ~= "string" or #source == 0 then
    error("Jkrouzt Hub download failed: loader source is empty", 0)
end

local compile = loadstring
if type(compile) ~= "function" then
    error("Jkrouzt Hub requires executor loadstring support", 0)
end

local entry, compileError = compile(source, "=Jkrouzt/loader.luau")
if not entry then
    error("Jkrouzt Hub loader compile failed: " .. tostring(compileError), 0)
end

return entry({ BaseUrl = BASE_URL })
