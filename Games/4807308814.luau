-- Games/4807308814: Break In 2 (Story), universe ID verified against public game records.
local ctx = ...
local MAIN_PLACE_IDS = { [13864667823] = true }
local LOBBY_PLACE_IDS = { [13864661000] = true, [14775231477] = true }
if LOBBY_PLACE_IDS[game.PlaceId] then
    local ok, modules = ctx.TryRequire("Features/BreakIn2/Lobby")
    return { Name = "Break In 2 — Lobby", Modules = ok and modules or {}, LoadErrors = ok and {} or { "Features/BreakIn2/Lobby failed to load: " .. tostring(modules) } }
end
if not MAIN_PLACE_IDS[game.PlaceId] then
    return { Name = "Break In 2 — Unsupported Place", Modules = {}, LoadErrors = { "PlaceId " .. tostring(game.PlaceId) .. " is not mapped by the supplied reference." } }
end
local ok, modules = ctx.TryRequire("Features/BreakIn2/Gameplay")
local loadErrors = {}
if not ok then loadErrors[#loadErrors + 1] = "Features/BreakIn2/Gameplay failed to load: " .. tostring(modules); modules = {} end
local envOk, envModules = ctx.TryRequire("Features/BreakIn2/Environment")
if envOk and type(envModules) == "table" then for _, def in ipairs(envModules) do modules[#modules + 1] = def end
else loadErrors[#loadErrors + 1] = "Features/BreakIn2/Environment failed to load: " .. tostring(envModules) end
local worldOk, worldModules = ctx.TryRequire("Features/BreakIn2/WorldTools")
if worldOk and type(worldModules) == "table" then for _, def in ipairs(worldModules) do modules[#modules + 1] = def end
else loadErrors[#loadErrors + 1] = "Features/BreakIn2/WorldTools failed to load: " .. tostring(worldModules) end
local advOk, advModules = ctx.TryRequire("Features/BreakIn2/Advanced")
if advOk and type(advModules) == "table" then for _, def in ipairs(advModules) do modules[#modules + 1] = def end
else loadErrors[#loadErrors + 1] = "Features/BreakIn2/Advanced failed to load: " .. tostring(advModules) end
return { Name = "Break In 2", Modules = modules, LoadErrors = loadErrors }
